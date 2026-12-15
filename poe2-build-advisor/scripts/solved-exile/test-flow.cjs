'use strict';
// 所有“网站”请求均由测试夹具本地响应。无需登录，测试结果不会进入角色目录。
const {chromium}=require('playwright-core');
const path=require('node:path'),fs=require('node:fs'),os=require('node:os'),assert=require('node:assert/strict'),zlib=require('node:zlib');
const {directory,sync,cfg}=require('./bridge.cjs'), {execute,saveBuild}=require('./refresh.cjs');
assert.equal(sync.character,'DemoHero','请通过仓库根目录 tests/smoke.ps1 -Browser 在临时副本中运行测试。');
assert.equal(process.env.POE2_ADVISOR_TEST,'isolated');
const output=fs.mkdtempSync(path.join(os.tmpdir(),'se-sandbox-'));
const xml='<PathOfBuilding2><Build level="99" className="Ranger" ascendClassName="Pathfinder" mainSocketGroup="1"/><Tree activeSpec="1"><Spec treeVersion="1_0" nodes="11916,50609"/></Tree><Items activeItemSet="1"><Item id="1">Rarity: NORMAL\nTraining Sword</Item><ItemSet id="1"><Slot name="Weapon 1" itemId="1"/></ItemSet></Items><Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true"><Gem nameSpec="Example" level="1"/></Skill></SkillSet></Skills></PathOfBuilding2>';
const pack=s=>zlib.deflateSync(Buffer.from(s)).toString('base64url');
const code=pack(xml);
function render({name,code,scenario,beforeCode}){
  const direct=scenario.startsWith('sync');
  const old=direct||scenario.startsWith('save')||['back','foreign','badbackup','defaultGuard'].includes(scenario);
  const title='Demo Pathfinder',buttons=(s)=>'<button>'+s+'</button>';
  const header=document.createElement('header'),zone=document.createElement('div'),pop=document.createElement('div');
  function editor(existing){
    header.innerHTML='<button id="menu" aria-label="构筑: '+(existing?title:'Dodge Roll 游侠')+'">构筑</button><button id="level">'+(existing?'等级 99 Pathfinder':'等级 1 游侠')+'</button><button id="share" aria-label="分享构筑">分享</button><div>生命<br>568<br>精魂<br>0<br>/<br>60<br>最大承受伤害<br>冰霜<br>522<br>抗性<br>冰霜<br>-37%<br>/<br>75%</div>';
    header.querySelector('#menu').onclick=direct?()=>console.error('BAD_TARGET'):builds;
    if(direct){
      const b=document.createElement('button');
      b.setAttribute('aria-label','同步 '+name+(scenario==='syncForeign'?'2':''));
      b.onclick=()=>{
        console.log('SYNC');
        if(scenario==='syncBlocked'){pop.innerHTML='<div role="alertdialog">是否同步？<button>确定</button></div>';return}
        const complete=()=>{imported=true;pop.replaceChildren();zone.innerHTML='<div role="status">已同步 '+name+'：自上次同步以来无变化</div>'};
        pop.innerHTML='<div role="alertdialog" data-testid="desk-character-sync-confirm"><p>使用 '+name+' 最新的装备、技能和天赋树覆盖当前角色？</p><select data-testid="desk-character-sync-select"><option>'+(scenario==='syncWrongSelection'?'Other':name)+'</option></select><button>取消</button><button data-testid="confirm-dialog-ok">覆盖并同步</button></div>';
        pop.querySelector('button:last-child').onclick=()=>{
          if(scenario!=='syncOk')console.error('BAD_TARGET');
          pop.innerHTML='<div role="alertdialog"><p>同步 '+name+'：保留你的配置吗？</p><button>重置为默认值</button><button>保留配置</button></div>';
          pop.querySelector('button').onclick=()=>console.error('BAD_TARGET');
          pop.querySelector('button:last-child').onclick=complete;
        };
      };
      header.append(b);
    }
    header.querySelector('#share').onclick=exportBuild;
  }
  let imported=false;
  function exportBuild(){
    pop.innerHTML='<div role="dialog"><button id="close">关闭</button><button id="more">更多导出选项</button></div>';
    pop.querySelector('#close').onclick=()=>pop.replaceChildren();
    if(direct){
      pop.querySelector('#more').setAttribute('aria-expanded','true');
      const b=document.createElement('button');b.innerText='下载 .xml';
      b.onclick=()=>console.log(imported?'DOWNLOAD_AFTER':'DOWNLOAD_BEFORE');
      pop.firstChild.append(b);return;
    }
    pop.querySelector('#more').onclick=e=>{e.target.textContent='显示代码';e.target.onclick=()=>{let ta=document.createElement('textarea');ta.readOnly=true;ta.value=imported?code:beforeCode;pop.firstChild.append(ta)}};
  }
  function builds(){
    zone.innerHTML='<div role="dialog">尚未保存 未保存的更改 <button id="tab">导入</button><button>新建文件夹</button><button>Path of Exile 2</button><button>保存</button>'+(scenario==='guarded'?buttons('丢弃更改'):'')+'</div>';
    if(['back','foreign','warning','duplicateTab','replaceList','alias'].includes(scenario)){
      zone.firstChild.insertAdjacentHTML('beforeend',buttons('回收站')+buttons('放弃').repeat(scenario==='alias'?1:3)+
        (scenario==='warning'?'未保存的更改将会丢失'+buttons('取消'):scenario==='duplicateTab'?buttons('导入'):scenario==='replaceList'?buttons('覆盖'):''));
      for(const b of zone.querySelectorAll('button:not(#tab)'))b.onclick=()=>console.error('BAD_TARGET');
    }
    zone.querySelector('#tab').onclick=listing;
  }
  function listing(){
    const jobLabel=scenario==='wrongclass'?'PathfinderExtra':scenario==='alias'?'追猎者':'Pathfinder';
    const one='<button data-id="target"><span>'+name+'</span><strong>等级 98 '+jobLabel+'</strong></button>';
    const rows=scenario==='similar'?'':scenario==='ambiguous'?one+one:one;
    zone.innerHTML='<div role="dialog"><button>我的构筑</button><button>导入</button><div><button>Path of Exile 1</button><button>Path of Exile 2</button></div><button aria-label="刷新角色列表" id="refresh">刷新</button><button id="other"><span>'+name+'a</span><strong>等级 99 Pathfinder</strong></button>'+rows+'</div>';
    zone.querySelector('#other').onclick=()=>console.error('BAD_TARGET');
    zone.querySelector('#refresh').onclick=()=>console.log('LIST_REFRESH');
    for(const b of zone.querySelectorAll('[data-id=target]'))b.onclick=()=>{
      console.log('CLICKED_TARGET');
      if(!old||scenario==='badbackup'){finish();return}
      zone.firstChild.setAttribute('aria-hidden','true');
      pop.innerHTML='<div role="alertdialog"><div>未保存的更改</div><div>“'+(['foreign','saveForeign'].includes(scenario)?'Other build':title)+'”有未保存的更改。加载另一个构筑将丢失这些更改。</div><button>取消</button><button id="discard">放弃</button><button>保存后加载</button></div>';
      pop.querySelector('button:last-child').onclick=()=>{console.log('SAVED');finish()};
      pop.querySelector('#discard').onclick=()=>{console.log('CONFIRMED');finish()};
    };
  }
  function finish(){
    imported=true;zone.replaceChildren();editor(true);
    pop.innerHTML='<div role="dialog">已导入,但缺少部分内容 有 1 个部分无法导入,未计入数值 天赋 22820<button>确定</button></div>';
    if(scenario.startsWith('notice')){
      pop.firstChild.innerHTML='已导入，但缺少部分内容 有 2 个部分无法导入，未计入数值 天赋 12345、67890<button>确定</button>'+
        (scenario==='noticeUnsafe'?buttons('保存后加载'):'');
    }
    pop.querySelector('button').onclick=()=>{
      if(['noticeUnsafe','noticeOff'].includes(scenario))console.error('BAD_TARGET');
      pop.replaceChildren();
    };
  }
  document.body.append(header,zone,pop);editor(old&&scenario!=='saveNoHeader');
}
function mock(scenario){
  const beforeCode=pack(scenario==='badbackup'?xml.replace('Pathfinder','OtherClass'):xml.replace('Training Sword','Original Sword'));
  return '<!doctype html><html><meta charset="utf-8"><body><script>('+render.toString()+')('+JSON.stringify({name:sync.character,code,scenario,beforeCode})+')</script></body></html>';
}
(async()=>{
 let syncs=0;
 cfg.folders=[output];
 let kind='ok',saved=0,wrong=0,clicked=0,replaced=0,refreshed=0;
 const srv=require('node:http').createServer((req,res)=>{res.writeHead(200,{'Content-Type':'text/html;charset=utf-8'});res.end(mock(kind))});
 await new Promise(r=>srv.listen(0,'127.0.0.1',r));
 const base='http://127.0.0.1:'+srv.address().port,local=path.join(output,'fixture-extension');
 fs.mkdirSync(local);
 for(const name of ['worker.js','page.js','manifest.json','help.html','icon16.png','icon48.png','icon128.png']){
   const original=path.join(directory,name),file=path.join(local,name);
   if(name.endsWith('.js')||name==='manifest.json'){
     let src=fs.readFileSync(original,'utf8').replaceAll('https://app.solvedexile.com',base).replace('/^https:\\/\\/app\\.solvedexile\\.com\\/poe2(?:\\/|$|[?#])/.test(s.url)',"s.url.startsWith(EDITOR)");
     if(name==='manifest.json'){const pkg=JSON.parse(src);pkg.content_scripts[0].matches=['http://127.0.0.1/poe2*'];src=JSON.stringify(pkg)}
     fs.writeFileSync(file,src,{flag:'wx'});
   }else fs.copyFileSync(original,file)
 }
 const ctx=await chromium.launchPersistentContext('',{channel:'chromium',headless:true,chromiumSandbox:true,serviceWorkers:'allow',args:['--disable-extensions-except='+local,'--load-extension='+local],viewport:{width:1440,height:920}});
 try{
   ctx.on('console',m=>{
     if(m.text()==='SYNC')syncs++;
     if(m.text()==='DOWNLOAD_BEFORE'||m.text()==='DOWNLOAD_AFTER'){
       const data=m.text()==='DOWNLOAD_AFTER'?xml:xml.replace('Training Sword','Original Sword');
       fs.writeFileSync(path.join(output,'Demo Pathfinder ('+Date.now()+').xml'),data,{flag:'wx'});
     }
     if(m.text()==='SAVED')saved++;if(m.text()==='BAD_TARGET')wrong++;if(m.text()==='CONFIRMED')replaced++;if(m.text()==='LIST_REFRESH')refreshed++;if(m.text()==='CLICKED_TARGET')clicked++});
   ctx.on('page',p=>p.on('pageerror',e=>console.error('page',e.message.slice(0,120))));
   await new Promise(r=>setTimeout(r,550));
   async function open(url){const p=await ctx.newPage();await p.goto(url)}
   for(const k of (process.argv.slice(2).length?process.argv.slice(2):['syncOk','syncForeign','syncBlocked','syncWrongSelection','syncNoConsent','saveNoHeader','saveForeign','saveBack','noticeOn','noticeOff','noticeUnsafe','defaultGuard','alias','back','foreign','badbackup','guarded','warning','duplicateTab','replaceList','wrongclass','ambiguous','similar'])){
     const prevSyncs=syncs;
     sync.confirmSync=k!=='syncNoConsent';sync.keepSyncConfigs=true;
     sync.syncTitle=k.startsWith('sync')?'Demo Pathfinder':'';
     sync.allowImportNotice=['noticeOn','noticeUnsafe'].includes(k);
     sync.allowDiscardAfterBackup=['back','foreign','badbackup'].includes(k);
     sync.approvedTitles=['Demo Pathfinder'];
     sync.saveAndLoadTitle=k.startsWith('save')?'Demo Pathfinder':'';
     kind=k;const prevSaved=saved,prevClicks=clicked,prevConfirm=replaced,prevRefreshed=refreshed;
     const initialPages=ctx.pages();
     const result=await execute({mode:'refresh',open,output,timeoutMs:29000,log:m=>console.log(m)});
     console.log(k,result.error||result.title, result.info||result.data?.stats);
     assert.equal(wrong,0);assert.equal(clicked-prevClicks,k.startsWith('notice')||k.startsWith('save')||['ok','badge','back','foreign','defaultGuard','alias'].includes(k)?1:0);
     assert.equal(saved-prevSaved,['saveNoHeader','saveBack'].includes(k)?1:0);
     if(k==='saveBack')assert.ok(result.data?.prior);
     assert.equal(replaced-prevConfirm,k==='back'?1:0);
     if(k==='back') {assert.equal(refreshed-prevRefreshed,1);assert.ok(result.data.prior);assert.ok(fs.readFileSync(result.data.prior,'utf8').includes('Original Sword'));}
     if(k.startsWith('sync')){
       assert.equal(syncs-prevSyncs,k==='syncForeign'?0:1);
       if(k==='syncOk'){
         assert.equal(result.data?.list,'toolbar');
         assert.ok(fs.readFileSync(result.data.prior,'utf8').includes('Original Sword'));
         assert.equal(fs.readFileSync(result.data.file,'utf8'),xml);
       }else assert.equal(result.error,k==='syncForeign'?'SYNC_TARGET':'OVERWRITE');
     }else if(k==='noticeOn'){
       assert.ok(result.ok);assert.equal(result.data.partial22820,false);
       assert.match(result.data.importNotice,/12345、67890/);
     }else if(k.startsWith('notice')){
       assert.equal(result.error,'PARTIAL');
     }else if(['ok','badge','back','alias','saveBack','saveNoHeader'].includes(k)){
       assert.ok(result.ok);assert.equal(fs.readFileSync(result.data.file,'utf8'),xml);
       assert.equal(result.data.partial22820,true);assert.equal(result.data.stats.spirit,'0/60');
       assert.equal(result.data.groups,1);assert.equal(result.data.listedLevel,98);assert.equal(result.data.stats.cold,'-37%/75%');
     }else assert.equal(result.error,k==='ambiguous'?'AMBIGUOUS':['guarded','foreign','saveForeign','defaultGuard','warning','duplicateTab','replaceList'].includes(k)?'OVERWRITE':k==='wrongclass'?'WRONG_CLASS':k==='badbackup'?'BACKUP':'NO_CHARACTER');
     for(let i=0;i<40&&ctx.pages().length>initialPages.length;i++)await new Promise(r=>setTimeout(r,75));
     assert.deepEqual(ctx.pages().map(p=>initialPages.indexOf(p)),initialPages.map((_,i)=>i),'任务标签应清理，原标签应保留');
     console.log('PASS',k);
   }
   assert.throws(()=>saveBuild({level:99,code:pack('<!DOCTYPE x>'+xml)},output),/INVALID_XML/);
   assert.throws(()=>saveBuild({level:99,code:pack(xml.replace('Pathfinder','Witch'))},output),/CLASS/);
   assert.throws(()=>saveBuild({level:99,code:pack(xml.replace('level="99"','level="30"'))},output),/LEVEL/);
   assert.throws(()=>saveBuild({level:99,code:pack(xml.replace('<Tree ','<Import lastCharacterHash="0000000000000000000000000000000000000000"/><Tree '))},output),/IDENTITY/);
   console.log('PASS DTD, wrong class, level mismatch and identity');
 }finally{
   await ctx.close(); srv.close();
   for(const f of ['worker.js','page.js','manifest.json','help.html','icon16.png','icon48.png','icon128.png'])fs.unlinkSync(path.join(local,f));
   fs.rmdirSync(local);
   for(const f of fs.readdirSync(output)) if(f.endsWith('.xml')||f.endsWith('.stats.json'))fs.unlinkSync(path.join(output,f));
   const old=path.join(output,'Backups');
   if(fs.existsSync(old)){for(const f of fs.readdirSync(old))if(/^before-\d+\.(?:xml|stats\.json)$/.test(f))fs.unlinkSync(path.join(old,f));fs.rmdirSync(old)}
   fs.rmdirSync(output);
 }
})().catch(e=>{console.error(String(e.stack).slice(0,450));process.exitCode=1});
