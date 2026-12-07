"""离线回归：停轮、用户中断以及已有改动的证据边界。"""
import asyncio
import contextlib
import io
import json
import pathlib
import tempfile
import unittest
from unittest.mock import patch
import sys
sys.dont_write_bytecode=True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'Resources'))
import relay
from workspace import snapshot, compare


class ServerFixture:
    def __init__(self, *args):
        self.closed=False
        self.events=asyncio.Queue()
        self.turn_started=asyncio.Event()
        self.rpc=[]
    async def open(self): pass
    async def close(self): self.closed=True
    async def call(self, method, params, timeout=None):
        self.rpc.append((method,params))
        if method=='account/read':return {'account':{'type':'chatgpt'}}
        if method=='turn/start':
            self.turn_started.set();return {'turn':{'id':'only-this-turn'}}
        return {}

class RelayTests(unittest.IsolatedAsyncioTestCase):
    async def status_for(self,decision,limit,final_check=None):
        calls=[]
        async def gemini(binary, directory, prompt, schema, conversation=""):
            if schema is relay.PLAN:return {'instruction':'根据要求处理','checks':['检查文件']},'one-chat'
            self.assertEqual(conversation,'one-chat')
            return {'decision':decision,'summary':'检查记录','next_instruction':'再检查一次'},'one-chat'
        async def turn(server,tid,project,instruction,round_no,verify_sample):
            self.assertEqual(tid,'test-thread'); calls.append(round_no)
            return {'reply':'已处理','diff':'','file_changes':[],'commands':[],'sample_check':final_check}
        async def attached(*args):return 'test-thread'
        with tempfile.TemporaryDirectory() as tmp,contextlib.ExitStack() as stack:
            for key,val in [('CodexServer',ServerFixture),('installed',lambda name:'test'),
                            ('gemini',gemini),('attach',attached),('codex_turn',turn),('lock_chat',lambda tid:io.StringIO())]:
                stack.enter_context(patch.object(relay,key,val))
            out=stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
            await relay.run_job({'project':tmp,'goal':'测试本地逻辑','limit':limit})
            events=[json.loads(s) for s in out.getvalue().splitlines()]
            return calls,events[-1]['status']
    async def test_round_limit(self):
        self.assertEqual(await self.status_for('revise',2),([1,2],'limit'))
    async def test_pass_stops(self):
        self.assertEqual(await self.status_for('accept',5),([1],'success'))
    async def test_needs_user(self):
        self.assertEqual(await self.status_for('needs_user',3),([1],'needsUser'))
    async def test_failed_local_sample(self):
        self.assertEqual(await self.status_for('accept',1,{'passed':False,'description':'未通过'}),([1],'limit'))
    async def test_interrupts_exact_turn(self):
        with tempfile.TemporaryDirectory() as tmp:
            server=ServerFixture()
            task=asyncio.create_task(relay.codex_turn(server,'test-thread',pathlib.Path(tmp),'检查文件',1,False))
            await asyncio.wait_for(server.turn_started.wait(),3)
            task.cancel()
            with self.assertRaises(asyncio.CancelledError):await task
            self.assertEqual(server.rpc[-1],('turn/interrupt',{'threadId':'test-thread','turnId':'only-this-turn'}))
    async def test_legacy_chat(self):
        with tempfile.TemporaryDirectory() as tmp:
            calls=[]
            class OldServer:
                async def call(self, method, params, timeout=None):
                    calls.append(method)
                    if method == "thread/turns/list":
                        raise relay.RelayError("legacy rollout does not support pagination")
                    if method == "thread/read":
                        return {"thread":{"cwd":tmp,"status":{"type":"notLoaded"},"turns":[{"status":"completed"}]}}
                    return {"thread":{"id":"same-chat"}}
            self.assertEqual(await relay.attach(OldServer(),pathlib.Path(tmp).resolve(),"same-chat","继续"),"same-chat")
            self.assertEqual(calls,["thread/read","thread/turns/list","thread/read","thread/resume"])

    async def test_busy_chat(self):
        with tempfile.TemporaryDirectory() as tmp:
            class BusyServer:
                async def call(self, method, params):
                    if method=="thread/read":return {"thread":{"cwd":tmp,"status":{"type":"active"}}}
                    if method=="thread/turns/list":return {"data":[{"status":"inProgress"}]}
                    raise AssertionError(method)
            with self.assertRaises(relay.RelayError):
                await relay.attach(BusyServer(),pathlib.Path(tmp).resolve(),"busy-chat","继续")

    def test_workspace_changes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp)
            (root/'old.txt').write_text('已存在的工作\n')
            (root/'edit.txt').write_text('起点\n')
            (root/'gone.txt').write_text('待删\n')
            before=snapshot(root,True)
            (root/'edit.txt').write_text('终点\n');(root/'added.txt').write_text('新增\n');(root/'gone.txt').unlink()
            (root/'.env').write_text('FAKE_SECRET')
            diff=compare(root,before,snapshot(root))
            self.assertIn('-起点',diff); self.assertIn('+终点',diff);self.assertIn('新增  added.txt',diff);self.assertIn('删除  gone.txt',diff)
            self.assertNotIn('old.txt',diff);self.assertNotIn('FAKE_SECRET',diff)
if __name__=='__main__':unittest.main(verbosity=2)
