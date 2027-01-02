param([string]$Root,[string]$Job,[string]$Name)
$ErrorActionPreference='Stop'
function check($ok,$msg){if(!$ok){throw $msg}}
function writeText($p,$s){[IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($false))}
function compileAsset($path){
 & $rc -nop4 -i $path >> "$Job\build.log" 2>> "$Job\build-errors.log"
 check ($LASTEXITCODE -eq 0) "Workshop compile failed: $path"
}
function buildSkin($id,$key,$src,$out,$stage){
 $from="$src\materials\velqire_art\$id"
 $model="$src\models\velqire_art\$id"
 $rel="models/custom_weapons/$key"
 $s="$src\$rel"
 $o="$out\$rel"
 check (!(Test-Path -LiteralPath $s) -and !(Test-Path -LiteralPath $o)) 'Workshop path already occupied'
 $created=@()
 try {
  foreach($d in @($s,$o)){
   New-Item -ItemType Directory -Path $d | Out-Null
   $created+=$d
  }
  New-Item -ItemType Directory -Path "$s\materials" | Out-Null
  Get-ChildItem -LiteralPath $model -Filter '*.fbx' -File | Copy-Item -Destination $s
  Get-ChildItem -LiteralPath $from -Filter '*.tga' -File | Copy-Item -Destination "$s\materials"
  $mat=[IO.File]::ReadAllText("$from\artwork.vmat").Replace("materials/velqire_art/$id/","$rel/materials/")
  $doc=[IO.File]::ReadAllText("$model\art_preview.vmdl").Replace("models/velqire_art/$id/","$rel/").Replace("materials/velqire_art/$id/","$rel/materials/")
  check (($doc+$mat) -notmatch 'velqire_art/') 'Unresolved resource path'
  writeText "$s\materials\artwork.vmat" $mat
  writeText "$s\$key.vmdl" $doc
  compileAsset "$s\materials\artwork.vmat"
  compileAsset "$s\$key.vmdl"
  $dest="$stage\$rel"
  [IO.Directory]::CreateDirectory("$dest\materials") | Out-Null
  $mdl="$o\$key.vmdl_c"
  $vmat="$o\materials\artwork.vmat_c"
  $refs=[Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($mdl))
  check ($refs.Contains("$rel/materials/artwork.vmat")) 'Model material link failed'
  $bytes=[Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($vmat))
  $textures=@([regex]::Matches($bytes,"$rel/materials/[a-z0-9_]+\.vtex") | ForEach-Object Value | Sort-Object -Unique)
  check ($textures.Count -gt 0 -and !$bytes.Contains('materials/velqire_art/')) 'Material texture links failed'
  foreach($t in $textures){
   $p="$out\${t}_c"
   check ((Get-Item -LiteralPath $p).Length -gt 0) 'Empty texture'
   Copy-Item -LiteralPath $p -Destination "$dest\materials"
  }
  Copy-Item -LiteralPath $vmat -Destination "$dest\materials"
  Copy-Item -LiteralPath $mdl -Destination $dest
  Copy-Item -LiteralPath $mdl -Destination $stage
 } finally {
  foreach($d in $created){Remove-Item -LiteralPath $d -Recurse -Force}
 }
}
check ($Name -cmatch '^[A-Za-z0-9][A-Za-z0-9 _-]{0,47}$') 'Invalid name'
$cs=@('D:\steam\steamapps\common\Counter-Strike Global Offensive','F:\SteamLibrary\steamapps\common\Counter-Strike Global Offensive',"${env:ProgramFiles(x86)}\Steam\steamapps\common\Counter-Strike Global Offensive") | Where-Object {Test-Path -LiteralPath "$_\game\csgo\gameinfo.gi"} | Select-Object -First 1
check $cs 'CS2 not found'
$rc="$cs\game\bin\win64\resourcecompiler.exe"
$src="$cs\content\csgo_addons\workshop_items"
$out="$cs\game\csgo_addons\workshop_items"
$inputDir="$Job\VELQIRE_Paint_Exports"
$meta=Get-Content -Raw -LiteralPath "$inputDir\$Name.meta.json" | ConvertFrom-Json
check ($meta.model_id -in 'awp','deagle') 'Only AWP and Desert Eagle supported'
$hash=[Security.Cryptography.SHA256]::Create()
foreach($ext in '.paint','.mesh','.meta.json'){
 $data=[IO.File]::ReadAllBytes("$inputDir\$Name$ext")
 $header=[Text.Encoding]::ASCII.GetBytes($ext+':'+$data.Length+':')
 [void]$hash.TransformBlock($header,0,$header.Length,$header,0)
 [void]$hash.TransformBlock($data,0,$data.Length,$data,0)
}
[void]$hash.TransformFinalBlock([byte[]]@(),0,0)
$digest=[BitConverter]::ToString($hash.Hash).Replace('-','').ToLowerInvariant()
$slug=($Name.ToLowerInvariant() -replace '[^a-z0-9]+','_').Trim('_')
$id=$slug.Substring(0,[Math]::Min(40,$slug.Length))+'_'+$digest.Substring(0,12)
$key=$meta.model_id+'_'+$id
$final="$Root\$key"
check (!(Test-Path -LiteralPath $final)) 'Skin already exists'
& "$PSScriptRoot\velqire-art.exe" --once --input $inputDir --csroot $cs > "$Job\converter.log" 2> "$Job\converter-errors.log"
check ($LASTEXITCODE -eq 0) 'See converter.log'
$r=Get-Content -LiteralPath "$src\materials\velqire_art\$id\VELQIRE_ART.json" -Raw | ConvertFrom-Json
check ($r.digest -eq $digest -and $r.status -eq 'complete') 'Artwork validation failed'
buildSkin $id $key $src $out "$Job\package"
[IO.Directory]::Move("$Job\package",$final)
"Ready: $key"

