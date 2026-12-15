'use strict';
const http=require('node:http'),fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),zlib=require('node:zlib');
const {spawn,spawnSync}=require('node:child_process');
const {sync,cfg,directory,getPair}=require('./bridge.cjs');
const host='127.0.0.1',port=38675,origin='http://'+host+':'+port;
const stages={syncConfirmed:'已核对同名角色并确认同步',configsKept:'已选择保留构筑配置',syncing:'正在同步当前绑定角色',saveAndLoad:'已核对指定标题，正在保存后加载',notice:'网站已导入部分内容，缺失项将标注在报告中',backup:'正在导出当前临时构筑',secured:'已读回并校验本机备份',priorSecured:'已核对同名临时构筑，继续载入',listRefresh:'已请求刷新角色列表',listReady:'角色列表已就绪',listCurrent:'没有单独刷新列表，接下来从账号重新导入实装',connecting:'扩展已连接',opening:'正在打开 Solved Exile',editor:'正在加载编辑器',builds:'正在打开构筑导入页',characters:'正在查找已登记的角色',identified:'已定位目标角色',importing:'正在从账号导入角色',relic:'已识别部族遗物 22820 提示',exporting:'正在导出验证后的构筑'};
const errors={DOWNLOAD:'未收到本次同名 XML，请检查下载目录及浏览器下载提示。',SYNC_TARGET:'当前构筑的角色同步按钮或标题不匹配。',BACKUP:'旧构筑备份未通过核验，保留原构筑。',LIST:'网站未确认角色列表就绪。',CHANGED:'操作期间原构筑发生变化或存在手动操作，已停止。',
  NOT_INSTALLED:'当前 Chrome 用户未响应，请加载扩展或确认使用了正确的 Chrome 用户。',DISCONNECT:'扩展连接中断。',INVALID:'扩展未通过本机签名校验。',BUSY:'已有一次更新进行中。',CANCELLED:'已取消。',TIMEOUT:'本次操作超时，未更新。',CONTROL:'无法连接扩展。',NAVIGATION:'专用网页已关闭或发生跳转。请确认登录状态。',LOGIN:'请先在这个 Chrome 用户中登录 Solved Exile 并完成游戏账号授权。',AUTH:'请亲自完成登录或网站验证。',RATE:'网站要求稍后再试。本次已停止。',OVERWRITE:'网页要求覆盖或丢弃内容，已停止。',WRONG_CLASS:'角色职业无法核对。请确认升华，并把网页显示的职业别名填入 bridge.classLabels。',NO_CHARACTER:'导入列表中找不到指定角色，检查联赛和当前账号。',AMBIGUOUS:'发现多个同名选项，未自动选取。',EDITOR:'未能加载 PoE2 编辑器。',WELCOME:'欢迎弹窗无法确认。',BUILDS:'找不到构筑菜单。',IMPORT:'找不到导入项。',GAME:'未找到 PoE2 选项。',DISABLED:'操作按钮当前不可用。',UNSAFE_BUTTON:'操作目标无法确认，已停止。',NO_CONFIRMATION:'未确认网页更新成功，保留上次快照。',TARGET_LAYOUT:'已找到目标角色，但无法确定导入按钮。',PARTIAL:'网站报告未识别的缺失内容，已停止，保留原快照。',IMPORT_FAILED:'网站提示导入失败。',SHARE:'未找到分享菜单。',EXPORT:'找不到构筑代码选项。',CODE:'未读到完整构筑代码。',LEVEL:'角色等级或网页等级不一致。',LEVEL_REGRESSION:'新快照等级低于历史记录，已跳过。',CLASS:'职业或升华不符。',SLOT:'装备槽引用缺失。',IDENTITY:'角色标识不匹配。',INCOMPLETE:'缺少武器、天赋或技能。',INVALID_XML:'没有通过 PoE2 XML 校验。',LAYOUT:'网页布局不符合预期。',CONFIG:'本机角色配置不完整。',INVALID_RESULT:'没有收到有效的导出。',VALIDATOR:'本机验证脚本未能执行。',FILE:'写入失败，未覆盖原存档。'};
const digest=b=>crypto.createHash('sha256').update(b).digest('hex');
function saveBuild(message,output=sync.folder,backup=false) {
  if(!Number.isInteger(message.level)||message.level<cfg.minLevel||message.level>100)throw Error('LEVEL');
  if(typeof message.code!=='string'||message.code.length>5*1024*1024||!/^[a-zA-Z0-9+/_-]+=*$/.test(message.code))throw Error('CODE');
  let raw;
  try{raw=zlib.inflateSync(Buffer.from(message.code,'base64url'),{maxOutputLength:16*1024*1024})}catch{throw Error('INVALID_XML')}
  const xml=raw.toString('utf8');
  if(!/^\s*(?:<\?xml[^?]*\?>\s*)?<PathOfBuilding2>/.test(xml)||/<!DOCTYPE/i.test(xml)||!/<\/PathOfBuilding2>\s*$/.test(xml))throw Error('INVALID_XML');
  if(!cfg.baseNames.includes(sync.character)||/[\\/:*?"<>|\0]/.test(sync.character))throw Error('CONFIG');
  fs.mkdirSync(output,{recursive:true});
  const tmp=path.join(output,'check-'+crypto.randomUUID()+'.part');
  fs.writeFileSync(tmp,raw,{flag:'wx'});
  try {
    const cmd=path.join(process.env.SystemRoot,'System32','WindowsPowerShell','v1.0','powershell.exe');
    const valid=spawnSync(cmd,['-NoProfile','-NonInteractive','-File',path.join(__dirname,'check-export.ps1'),'-Candidate',tmp,'-PageLevel',String(message.level)],{encoding:'utf8',timeout:15000,windowsHide:true});
    const answer=valid.stdout?.trim().replace(/^\ufeff/,'')||'';
    if(valid.status!==0)throw Error(Object.hasOwn(errors,answer)?answer:'VALIDATOR');
    let summary;try{summary=JSON.parse(answer)}catch{throw Error('VALIDATOR')}
    if(summary.level!==message.level || !summary.slots||!summary.groups||!summary.nodes)throw Error('INVALID_XML');
    const stats={};
    for(const [k,v] of Object.entries(message.stats||{})) if(/^(?:life|mana|spirit|es|armour|evasion|fire|cold|lightning|chaos|str|dex|int|lifeRegen|manaRegen)$/.test(k)&&typeof v==='string'&&/^[-+−\d.,%/]{1,32}$/.test(v))stats[k]=v;
    const dt=new Date(),ts=dt.toISOString(),when=ts.replace(/\D/g,'');
    const base=path.join(output,backup?'before-'+when:sync.character+' ('+when+')');
    const data={source:backup?'Solved Exile local backup':'Solved Exile',character:backup?message.title:sync.character,at:ts,sha256:digest(raw),...summary,partial22820:!!message.partial,importNotice:typeof message.importNotice==='string'?message.importNotice.replace(/[\x00-\x1f\x7f]/g,' ').slice(0,1500):'',listedLevel:!backup&&Number.isInteger(message.listedLevel)?message.listedLevel:null,stats};
    fs.writeFileSync(base+'.stats.json',JSON.stringify(data,null,2)+'\n',{flag:'wx'});
    fs.copyFileSync(tmp,base+'.xml',fs.constants.COPYFILE_EXCL);
    if(digest(fs.readFileSync(base+'.xml'))!==data.sha256)throw Error(backup?'BACKUP':'FILE');
    return {...data,file:base+'.xml'};
  } finally {fs.rmSync(tmp,{force:true})}
}
// 只接受本阶段新增的同名下载。不读浏览器历史，不删除下载。
function watchXml(title){
  const files=()=>[...new Set(cfg.folders.flatMap(dir=>{
    try{return fs.readdirSync(dir).filter(n=>n.startsWith(title)&&/^(?: \(\d+\))?\.xml$/i.test(n.slice(title.length))).map(n=>path.resolve(dir,n))}
    catch{return []}
  }))];
  const old=new Set(files()),start=Date.now();
  return async ()=>{
    let previous;
    while(Date.now()-start<15000){
      const added=files().filter(f=>!old.has(f));
      if(added.length>1)throw Error('AMBIGUOUS');
      if(added.length){
        const f=added[0],st=fs.lstatSync(f);
        if(!st.isFile()||st.mtimeMs<start-2000||st.size>16*1024*1024)throw Error('FILE');
        if(st.size&&previous===st.size)return zlib.deflateSync(fs.readFileSync(f)).toString('base64url');
        previous=st.size;
      }
      await new Promise(r=>setTimeout(r,210));
    }
    throw Error('DOWNLOAD');
  };
}
function launch(url){
  const exe=[process.env.ProgramFiles,process.env['ProgramFiles(x86)'],process.env.LOCALAPPDATA].filter(Boolean).map(p=>path.join(p,'Google','Chrome','Application','chrome.exe')).find(f=>fs.existsSync(f));
  if(!exe || !url.startsWith(origin+'/run/'))throw Error('找不到 Chrome 或更新地址不符合要求。');
  const handle=spawn(exe,['--new-tab',url],{stdio:'ignore',windowsHide:false,shell:false});
  handle.on('error',()=>console.error('Chrome 未打开，请检查系统的应用权限。'));handle.unref();
}

function html(id,request,nonce) {
  return '<!doctype html><html lang="zh-CN"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>PoE2 · 更新角色</title><style nonce="'+nonce+'">'+
  'body{background:#0c151e;color:#dce9f4;font:16px/1.8 system-ui,"Microsoft YaHei",sans-serif;margin:0;padding:12vh 20px}main{max-width:610px;margin:auto;border:1px solid #2c455a;border-radius:16px;padding:34px;background:#121f2c}b{font-size:13px;color:#fad38c;letter-spacing:2px}h1{font-size:26px;margin:8px 0 20px}p{color:#9acfe9}small{color:#a8bac6}ol{padding-left:24px}code{background:#1e3347;border-radius:6px;padding:4px 8px;user-select:all}li{padding:6px 0}</style></head>'+
  '<body><main><b>POE 2　/　SOLVED EXILE</b><h1 id="title">正在连接角色更新助手</h1><p id="message">仅处理本次更新请求，请暂时保留这个标签页。</p>'+
  '<div id="help" hidden><ol><li>在当前 Chrome 地址栏输入 <code>chrome://extensions</code></li><li>打开右上角的「开发者模式」，点左上角「加载已解压的扩展程序」。</li><li>选择安装脚本输出的 <code>Chrome</code> 文件夹，再运行连接检查。</li></ol></div>'+
  '<small>此页由本机临时打开。账号登录与网站验证由你本人完成。</small></main><script nonce="'+nonce+'">'+
  'const extId='+JSON.stringify(id)+', job='+JSON.stringify(request).replace(/</g,'\\u003c')+';('+browserClient.toString()+')()</script></body></html>';
}
function browserClient(){
  const title=document.getElementById('title'),message=document.getElementById('message');
  let channel,done=false,seen=false,chain=Promise.resolve();
  const status=(heading,note)=>{title.textContent=heading;message.textContent=note||''};
  async function deliver(m){
    if(done)return;
    if(!m.stage&&!Object.hasOwn(m,'backup'))done=true;
    try {
      const res=await fetch('/result/'+job.job.nonce,{method:'POST',headers:{'Content-Type':'application/json','X-Request':'poe2-local-v1'},body:JSON.stringify(m),cache:'no-store',referrerPolicy:'no-referrer'});
      if(!res.ok)throw Error();
      const r=await res.json();
      status(r.title,r.text);
      if(r.install)document.getElementById('help').hidden=false;
      if(r.verifiedBackup && channel)channel.postMessage({verifiedBackup:true});
      if(r.done){done=true;if(channel&&seen)channel.postMessage({ack:true});else if(channel)channel.disconnect();}
    }catch{done=true;try{channel?.disconnect()}catch{};status('这次连接已结束','无需刷新此页。请回到 Codex 查看结果。')}
  }
  function queue(m){chain=chain.then(()=>deliver(m))}
  if(!globalThis.chrome?.runtime?.connect){queue({error:'NOT_INSTALLED'});return}
  try{
    channel=chrome.runtime.connect(extId,{name:'poe2-local-v1'});
    channel.onMessage.addListener(m=>{seen=true;queue(m)});
    channel.onDisconnect.addListener(()=>{void chrome.runtime.lastError;if(!done)queue({error:seen?'DISCONNECT':'NOT_INSTALLED'})});
    channel.postMessage(job);
  }catch{queue({error:'NOT_INSTALLED'})}
}
async function execute({mode='refresh',open=launch,output=sync.folder,log=console.log,timeoutMs=126000}={}){
  if(!['refresh','inspect','check','reload'].includes(mode))throw Error('仅支持 refresh、inspect、check、reload。');
  if(mode==='refresh' && sync.enabled!==true)throw Error('网页更新已停用，未打开 Chrome。');
  const {id,key,privateKey}=getPair();
  const manifest=JSON.parse(fs.readFileSync(path.join(directory,'manifest.json'),'utf8'));
  if(manifest.key!==key)throw Error('本机签名与扩展版本不一致。');
  const nonce=crypto.randomBytes(24).toString('hex');
  const name=cfg.ascendancy && !/^None$/i.test(cfg.ascendancy)?cfg.ascendancy:cfg.baseClass;
  const aliases=sync.classLabels??[];
  const titles=sync.approvedTitles??[];
  const validLabels=a=>Array.isArray(a)&&a.length<=24&&a.every(v=>typeof v==='string'&&v.trim()&&v.length<=128);
  if(!validLabels([name])||!validLabels(aliases)||!validLabels(titles)||!Number.isInteger(cfg.minLevel)||cfg.minLevel<1||cfg.minLevel>100)throw Error(errors.CONFIG);
  const classLabels=[...new Set([name,...(name==='Knight'?['骑士','騎士']:[]),...aliases])];
  const saveTitle=mode==='refresh'&&titles.includes(sync.saveAndLoadTitle)?sync.saveAndLoadTitle:'';
  if(mode==='refresh'&&sync.saveAndLoadTitle&&!saveTitle)throw Error(errors.CONFIG);
  const syncTitle=mode==='refresh'?sync.syncTitle??'':'';
  if(syncTitle!==''&&!validLabels([syncTitle]))throw Error(errors.CONFIG);
  const job={syncTitle,confirmSync:!!syncTitle&&sync.confirmSync===true,
    keepSyncConfigs:!!syncTitle&&sync.confirmSync===true&&sync.keepSyncConfigs===true,mode,nonce,time:Date.now(),character:sync.character,minLevel:cfg.minLevel,ascendancy:cfg.ascendancy,classLabels,backupAllowed:mode==='refresh'&&!syncTitle&&!saveTitle&&sync.allowDiscardAfterBackup===true&&titles.length>0,saveTitle:syncTitle?'':saveTitle,allowedTitles:titles,allowImportNotice:mode==='refresh'&&sync.allowImportNotice===true};
  const signature=crypto.sign('sha256',Buffer.from(JSON.stringify(job)),privateKey).toString('base64');
  const nonceCsp=crypto.randomBytes(16).toString('hex');
  const shell=html(id,{job,signature},nonceCsp);
  return new Promise((resolve,reject)=>{
    let served=false,finished=false,timer,downloadXml,prior=null,list='unknown',step='start',authorized=false,imported=false,exported=false;
    function end(result){
      if(finished)return;
      finished=true;clearTimeout(timer);
      setTimeout(()=>{server.close();server.closeAllConnections();resolve(result)},320);
    }
    const server=http.createServer(async (req,res)=>{
      const headers={'Cache-Control':'no-store','Referrer-Policy':'no-referrer','X-Frame-Options':'DENY','X-Content-Type-Options':'nosniff','Cross-Origin-Resource-Policy':'same-origin','Content-Security-Policy':"default-src 'none'; base-uri 'none'; script-src 'nonce-"+nonceCsp+"'; style-src 'nonce-"+nonceCsp+"'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'"};
      const reply=(code,body,type='application/json')=>{res.writeHead(code,{...headers,'Content-Type':type+'; charset=utf-8'});res.end(body)};
      const deny=()=>reply(404,'{}');
      if(finished||req.headers.host!==host+':'+port||req.socket.remoteAddress!==host)return deny();
      if(req.method==='GET'&&req.url==='/run/'+nonce&&!served) {
        served=true;reply(200,shell,'text/html');return;
      }
      if(!served||req.method!=='POST'||req.url!=='/result/'+nonce||req.headers.origin!==origin||req.headers['x-request']!=='poe2-local-v1'||req.headers['content-type']!=='application/json'||req.headers['sec-fetch-site']!=='same-origin')return deny();
      let msg;
      try{
        const chunks=[];let total=0;
        for await(const c of req){total+=c.length;if(total>6*1024*1024)return deny();chunks.push(c)}
        msg=JSON.parse(Buffer.concat(chunks).toString('utf8'));
        if(!msg||typeof msg!=='object'||finished)return deny();
      }catch{return deny()}
      if(typeof msg.stage==='string'&&Object.hasOwn(stages,msg.stage)){
        step=msg.stage;
        if(['listCurrent','listRefresh','listReady'].includes(step))list=step;
        if(step==='identified')authorized=true;
        if(step==='importing'&&authorized&&!job.syncTitle)imported=true;
        if(step==='syncing'&&job.syncTitle&&prior&&authorized){imported=true;list='toolbar'}
        if(step==='exporting'&&imported)exported=true;
        if(job.syncTitle&&(step==='backup'||step==='exporting'))downloadXml=watchXml(job.syncTitle);
        log(stages[step]);
        reply(200,JSON.stringify({title:stages[step],text:'完成后将自动返回结果。'}));return;
      }
      const canBackup=job.syncTitle?job.syncTitle===msg.title:
        (job.backupAllowed||job.saveTitle===msg.title)&&job.allowedTitles.includes(msg.title);
      if(msg.download===true&&downloadXml&&((step==='backup'&&canBackup&&!prior&&msg.backup===null)||
          (step==='exporting'&&exported&&msg.code===null))){
        const read=downloadXml;downloadXml=null;
        try{msg[step==='backup'?'backup':'code']=await read()}
        catch(e){msg.error=Object.hasOwn(errors,e.message)?e.message:'FILE'}
        if(finished)return deny();
      }
      if(mode==='refresh'&&step==='backup'&&canBackup&&!prior&&typeof msg.backup==='string'){
        try{
          prior=saveBuild({code:msg.backup,level:msg.level,title:msg.title},path.join(output,'Backups'),true);
          log('网页原构筑已存至 '+prior.file);
          reply(200,JSON.stringify({verifiedBackup:true,title:'已完整备份当前构筑',text:'正在获取最新角色。'}));return;
        }catch{msg.error='BACKUP'}
      }
      let result;
      if(msg.check===true && mode==='check')result={ok:true,title:'扩展已连接',text:'版本 '+String(msg.version).slice(0,12)+'，没有读取角色。'};
      else if(msg.reload===true && mode==='reload')result={ok:true,title:'正在重新加载本机扩展',text:'已接收本机签名指令。'};
      else if(msg.inspected===true&&mode==='inspect'&&authorized)result={ok:true,title:'已找到登记的角色',text:'未执行导入或保存。'};
      else if(msg.code&&mode==='refresh'&&exported){
        try {
          if(job.syncTitle&&msg.level<prior.level)throw Error('LEVEL_REGRESSION');
          const data=saveBuild(msg,output);
          data.list=list;if(prior)data.prior=prior.file;
          result={ok:true,title:'角色已更新',text:'已保存 '+data.level+' 级角色。返回 Codex 查看分析。',data};
        }catch(e){msg.error=Object.hasOwn(errors,e.message)?e.message:'FILE'}
      }
      if(!result){
        const error=typeof msg.error==='string'&&Object.hasOwn(errors,msg.error)?msg.error:'INVALID_RESULT';
        const info=Object.fromEntries(Object.entries(msg.info||{}).filter(([k,v])=>/^[A-Za-z0-9]{1,20}$/.test(k)&&(typeof v==='boolean'||Number.isInteger(v))));
        result={ok:false,install:error==='NOT_INSTALLED',error,step,info,title:error==='NOT_INSTALLED'?'请在当前 Chrome 加载扩展':'本次没有更新角色',text:errors[error]};
      }
      reply(200,JSON.stringify({title:result.title,text:result.text,ok:result.ok,done:true,install:result.install}));
      end(result);
    });
    server.on('error',e=>{clearTimeout(timer);reject(Error(e.code==='EADDRINUSE'?'上一次本地请求仍在处理或本机端口被占用。':'无法启动本次本地请求。'))});
    server.listen(port,host,()=>{
      timer=setTimeout(()=>end({ok:false,error:'TIMEOUT',step,text:served?errors.TIMEOUT:'Chrome 未打开本机控制页。请检查当前 Chrome 访问权限。'}),timeoutMs);
      Promise.resolve().then(()=>open(origin+'/run/'+nonce)).catch(()=>end({ok:false,error:'LAUNCH',text:'无法启动本机 Chrome。'}));
    });
  });
}
if(require.main===module) execute({mode:process.argv[2]||'refresh'}).then(r=>{
  console.log(r.title||'未更新',r.text);
  if(r.data)console.log(JSON.stringify(r.data));
  if(!r.ok){console.log(r.error,r.step,JSON.stringify(r.info||{}));process.exitCode=2;}
}).catch(e=>{console.error(e.message);process.exitCode=1});
module.exports={execute,saveBuild};
