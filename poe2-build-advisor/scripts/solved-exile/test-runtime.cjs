const {chromium}=require('playwright-core'),path=require('node:path'), fs=require('node:fs');
const {directory,getPair}=require('./bridge.cjs'),{execute}=require('./refresh.cjs');
if(process.env.POE2_ADVISOR_TEST!=='isolated')throw Error('请通过 tests/smoke.ps1 -Browser 在临时副本中运行。');
(async()=>{
 const ctx=await chromium.launchPersistentContext('',{channel:'chromium',chromiumSandbox:true,headless:true,args:['--disable-extensions-except='+directory,'--load-extension='+directory],viewport:{width:1440,height:920}});
 try{
 ctx.on('page',p=>{
  p.on('pageerror',e=>console.log('pageError',e.message.slice(0,120)));
  p.on('console',m=>{if(m.type()==='error')console.log('browser',m.text().slice(0,96))});
 });
 await new Promise(r=>setTimeout(r,800));
 console.log('Worker',ctx.serviceWorkers().map(s=>s.url()),'expected',getPair().id);
 const open=async url=>{const p=await ctx.newPage();await p.goto(url);};
 // 正式安装来自 chrome://extensions。命令行临时加载的测试扩展不具备跨重新加载的安装状态。
 const outcome=await execute({mode:'check',open,timeoutMs:7500});console.log(outcome);
 if(!outcome.ok) process.exitCode=1;
 const noAuth=async url=>{
   const p=await ctx.newPage();await p.route(url,async route=>{
     const res=await route.fetch();
     const body=(await res.text()).replace(/"signature":"[^"]+"/,'"signature":"AA=="');
     await route.fulfill({response:res,body});
   });
   await p.goto(url);
 };
 const invalid=await execute({mode:'check',open:noAuth,timeoutMs:7000});console.log('错误签名',invalid.error);
 if(invalid.error!=='INVALID')process.exitCode=1;
 }finally{await ctx.close()}
})().catch(e=>{console.error(e.message.slice(0,320));process.exitCode=1});
