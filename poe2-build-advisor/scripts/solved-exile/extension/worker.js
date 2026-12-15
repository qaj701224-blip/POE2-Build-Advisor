'use strict';
// 只接收本机一个短时签名请求，只向本次新建的编辑器标签发送固定操作。
const ORIGIN='http://127.0.0.1:38675';
const EDITOR='https://app.solvedexile.com/poe2';
const enc = new TextEncoder();
const bytes = t=>Uint8Array.from(atob(t),c=>c.charCodeAt(0));
let active=null;
const used=new Map();
async function authenticate(job,signature,url) {
  if(!job||!['check','inspect','refresh','reload'].includes(job.mode)||typeof job.nonce!=='string'||!/^[a-f0-9]{48}$/.test(job.nonce)) return false;
  if(url!==ORIGIN+'/run/'+job.nonce || !Number.isSafeInteger(job.time) || Math.abs(Date.now()-job.time)>60000) return false;
  if(typeof job.character!=='string'||!job.character.trim()||job.character.length>90||typeof signature!=='string') return false;
  const key=await crypto.subtle.importKey('spki',bytes(chrome.runtime.getManifest().key),{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['verify']);
  const valid=await crypto.subtle.verify('RSASSA-PKCS1-v1_5',key,bytes(signature),enc.encode(JSON.stringify(job)));
  for(const [id,t] of used) if(t<Date.now()-120000) used.delete(id);
  if(!valid||used.has(job.nonce)) return false;
  used.set(job.nonce,Date.now());return true;
}
chrome.runtime.onConnectExternal.addListener(port=>{
  const sender=port.sender;
  if(port.name!=='poe2-local-v1'||sender?.origin!==ORIGIN||sender.frameId!==0||!sender.tab?.id||
      !sender.url?.startsWith(ORIGIN+'/run/')) {port.disconnect();return;}
  let started=false,disconnected=false,controlTab=sender.tab.id,task=null;
  const send=m=>{if(!disconnected)try{port.postMessage(m)}catch{}};
  const clean=()=>{if(task){clearTimeout(task.expiry);try{task.page?.disconnect()}catch{};if(active===task)active=null;}};
  const finish=(msg)=>{
    task.done=true;
    task.keepEditor=['AUTH','LOGIN','NAVIGATION'].includes(msg.error)||!!msg.info?.userInteracted;
    clearTimeout(task.expiry);
    // 保持端口直到本机确认收到结果，避免关闭已跳转或有人接管的标签。
    if(active===task)active=null;
    task.expiry=setTimeout(clean,30000);
    send(msg);
  };
  port.onDisconnect.addListener(()=>{disconnected=true;clean()});
  port.onMessage.addListener(async message=>{
    if(started) {
      if(message?.verifiedBackup===true && task?.pendingBackup && active===task && !task.done){
        task.pendingBackup=false;
        if(!task.job.syncTitle){task.page.postMessage({verifiedBackup:true});return}
        // 一个标签只下载一次。仅在本机读回校验成功后交接，下一页必须重新核对。
        try{
          if(task.touched||task.left||!task.before)return finish({error:'CHANGED'});
          const previous=task.pageId;
          task.pageId=null;
          const original=task.page;
          task.page=null;
          original.disconnect();
          await chrome.tabs.remove(previous);
          if(disconnected||task.done||active!==task)return;
          task.resume=true;
          const next=await chrome.tabs.create({url:EDITOR,active:true});
          task.pageId=next.id;
        }catch{finish({error:'CONTROL'})}
        return;
      }
      if(message?.ack===true && task && !task.acked && (task.done||task.pendingBackup)) {
        task.acked=true;
        if(task.pageId&&task.page&&!task.keepEditor&&!task.touched&&!task.left)
          await chrome.tabs.remove(task.pageId).catch(()=>{});
        clean();
        if(!disconnected) await chrome.tabs.remove(controlTab).catch(()=>{});
        if(task.job.mode==='reload')chrome.runtime.reload();
      }
      return;
    }
    started=true;
    try {
      if(!(await authenticate(message?.job,message?.signature,sender.url))) {send({error:'INVALID'});return;}
      if(disconnected)return;
      if(active){send({error:'BUSY'});return;}
      task={job:message.job,send,finish,done:false,closable:false};
      active=task;
      if(task.job.mode==='reload'){task.closable=true;finish({reload:true});return;}
      if(task.job.mode==='check') {task.closable=true;finish({check:true,version:chrome.runtime.getManifest().version});return;}
      task.expiry=setTimeout(()=>{if(active===task)finish({error:'TIMEOUT'})},110000);
      send({stage:'connecting'});
      const tab=await chrome.tabs.create({url:EDITOR,active:true});
      if(disconnected||task.done)return;
      task.pageId=tab.id;
      send({stage:'opening'});
    } catch { finish({error:'CONTROL'}) }
  });
});
chrome.runtime.onConnect.addListener(page=>{
  const s=page.sender,t=active;
  if(!t||t.done||t.page||page.name!=='se-editor-v1'||s.frameId!==0||!s.tab?.id||s.tab.id!==t.pageId||
      !/^https:\/\/app\.solvedexile\.com\/poe2(?:\/|$|[?#])/.test(s.url)) {page.disconnect();return;}
  t.page=page;
  page.onDisconnect.addListener(()=>{if(t.page!==page)return;t.left=true;if(t===active&&!t.done)t.finish({error:'NAVIGATION'})});
  page.onMessage.addListener(m=>{
    if(t.page!==page)return;
    if(m?.touched===true){t.touched=true;return;}
    if(active!==t||t.done||!m)return;
    const canBackup=t.job.syncTitle?t.job.syncTitle===m.title:
      (t.job.backupAllowed||t.job.saveTitle===m.title)&&t.job.allowedTitles.includes(m.title);
    const download=!!t.job.syncTitle&&m.download===true;
    if(((download&&m.backup===null)||(typeof m.backup==='string'&&m.backup.length<5*1024*1024)) && t.job.mode==='refresh' && canBackup && !t.backupSent){
      if(t.job.syncTitle)t.before={level:m.level,stats:m.stats};
      t.pendingBackup=true;t.backupSent=true;t.send({backup:m.backup,download,level:m.level,title:m.title});return;
    }
    if(m.stage||m.note){t.send(m);return;}
    if(m.error){t.finish(m);return;}
    if(m.inspected && t.job.mode==='inspect'){t.closable=true;t.finish({inspected:true});return;}
    if(t.job.mode==='refresh'&&((download&&m.code===null)||(typeof m.code==='string'&&m.code.length<5*1024*1024))){
      t.closable=true;t.finish({code:m.code,download,level:m.level,partial:!!m.partial,importNotice:m.importNotice,stats:m.stats||{},listedLevel:m.listedLevel});return;
    }
    t.finish({error:'INVALID_RESULT'});
  });
  page.postMessage({resume:t.resume?t.before:null,confirmSync:t.job.confirmSync,keepSyncConfigs:t.job.keepSyncConfigs,syncTitle:t.job.syncTitle,mode:t.job.mode,character:t.job.character,minLevel:t.job.minLevel,ascendancy:t.job.ascendancy,classLabels:t.job.classLabels,backupAllowed:t.job.backupAllowed,saveTitle:t.job.saveTitle,allowedTitles:t.job.allowedTitles,allowImportNotice:t.job.allowImportNotice===true});
});
