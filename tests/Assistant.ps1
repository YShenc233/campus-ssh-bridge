#Requires -Version 5.1
# Node.js only evaluates the pure command builder. No generated command is run.
$ErrorActionPreference='Stop'
$html=Get-Content -LiteralPath "$PSScriptRoot\..\docs\assistant.html" -Raw -Encoding utf8
$js=[regex]::Match($html,'(?s)<script>(.*?)</script>').Groups[1].Value
$test=@'
const assert=require('node:assert/strict');
const opts={a:'100.90.0.1',b:'100.90.0.2',user:'campus-relay',port:'2222',login:'demo',ips:'192.168.50.8\n192.168.50.9',mode:'fixed',step:'install'};
const out=[];
for (const step of ['install','update','repair','client','check']) {
  const cmd=build({...opts,step});
  if(['install','update','repair'].includes(step))assert.ok(cmd.includes('\n# .\\')&&cmd.endsWith(' -Apply'));
  if(step==='client')assert.match(cmd,/-UseOriginalCommand/);
  if(step==='check')assert.match(cmd,/-p 2222 demo@192\.168\.50\.8/);
  out.push(cmd);
}
const dyn=build({...opts,step:'update',mode:'all'});
assert.match(dyn,/-AllPorts/);
out.push(dyn);
for(const bad of [{ips:'10.1.1.2\n10.1.1.2'},{ips:'192.168.0.*'},{ips:'1.2.3.4'},{user:'a;echo'},{a:opts.b},{port:'65536'},{port:'123;id'},{ips:"10.0.0.1'"}])assert.throws(()=>build({...opts,...bad}));
console.log(JSON.stringify(out));
'@
$out=($js.Substring(0,$js.IndexOf('const tips='))+$test) | node
if ($LASTEXITCODE -ne 0) {throw 'Browser command builder failed'}
$cases=$out|ConvertFrom-Json
foreach($cmd in $cases) {$null=[scriptblock]::Create($cmd.Replace('# .\','.\'))}
Write-Host "PASS: $($cases.Count) helper workflows, PowerShell parsing and unsafe input rejection"
if ($cases.Count -ne 6) {throw "Missing workflows"}
