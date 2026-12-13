'use strict';
// 本地请求的签名密钥只放在当前 Windows 用户目录，和游戏、网站账号无关。
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
const root = path.resolve(__dirname,'../..');
const configFile=path.join(root,'config.json');
if(!fs.existsSync(configFile))throw Error('未绑定角色。请先在仓库根目录运行 install.ps1，详见 README.md。');
const cfg = JSON.parse(fs.readFileSync(configFile,'utf8').replace(/^\ufeff/,'')).solvedExile;
const sync = cfg.bridge;
if(!sync || !sync.folder || !sync.character || !path.isAbsolute(sync.folder) || !cfg.folders.includes(sync.folder)) throw Error('请先在 config.json 中配置 Solved Exile 的本地输出目录和角色。');
const directory = path.join(sync.folder,'Chrome');
const privateFile=path.join(process.env.LOCALAPPDATA || require('node:os').homedir(),'POE2-Build-Advisor','local-request-v1.pem');
function getPair(setup=false) {
  if(setup && !fs.existsSync(privateFile)) {
    const pair=crypto.generateKeyPairSync('rsa',{modulusLength:2048});
    fs.mkdirSync(path.dirname(privateFile),{recursive:true});
    fs.writeFileSync(privateFile,pair.privateKey.export({type:'pkcs8',format:'pem'}),{flag:'wx',mode:0o600});
  }
  if(!fs.existsSync(privateFile)) throw Error('尚未初始化本机扩展。请运行 node bridge.cjs install');
  const privateKey=crypto.createPrivateKey(fs.readFileSync(privateFile));
  const pub=crypto.createPublicKey(privateKey).export({type:'spki',format:'der'});
  const id=crypto.createHash('sha256').update(pub).digest('hex').slice(0,32).replace(/[0-9a-f]/g,d=>String.fromCharCode(97+parseInt(d,16)));
  return {privateKey,key:pub.toString('base64'),id};
}
function install(){
  const {key,id}=getPair(true);
  const manifest={
    manifest_version:3,name:'PoE2 角色更新助手',short_name:'PoE2 BD',version:'1.0.4',
    description:'仅应本机已签名请求，在 Solved Exile 的独立标签页导入指定 PoE2 角色。不会登录、发布或覆盖构筑。',
    key,
    background:{service_worker:'worker.js'},
    content_scripts:[{matches:['https://app.solvedexile.com/poe2*'],js:['page.js'],run_at:'document_idle'}],
    externally_connectable:{matches:['http://127.0.0.1/*']},
    action:{default_title:'PoE2 角色更新助手',default_popup:'help.html'},
    icons:{'16':'icon16.png','48':'icon48.png','128':'icon128.png'}
  };
  const source=path.join(__dirname,'extension');
  fs.mkdirSync(directory,{recursive:true});
  const target=path.join(directory,'manifest.json');
  if(fs.existsSync(target) && JSON.parse(fs.readFileSync(target,'utf8')).key!==key) throw Error('已有另一个扩展，请保留原目录。');
  if(!fs.existsSync(target) && fs.readdirSync(directory).length) throw Error('扩展目录非空，已停止以保护原文件。');
  for(const f of ['worker.js','page.js','help.html','icon16.png','icon48.png','icon128.png']) fs.copyFileSync(path.join(source,f),path.join(directory,f));
  fs.writeFileSync(target,JSON.stringify(manifest,null,2)+'\n');
  console.log('Chrome 扩展已准备好',directory,id);
}
if(require.main===module) {
  if(process.argv[2] !== 'install') throw Error('请使用 node bridge.cjs install');
  install();
}
module.exports={root,cfg,sync,directory,getPair};
