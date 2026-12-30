$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
$b=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($env:BNET_CLIENT_ID.Trim()):$($env:BNET_CLIENT_SECRET.Trim())"))
$t=(Invoke-RestMethod -Method Post https://oauth.battle.net/token -Headers @{Authorization="Basic $b"} -Body @{grant_type='client_credentials'}).access_token
function A($c,$e='profile-forever-eu'){ $s=if($c.Contains('?')){'&'}else{'?'}; try{Invoke-RestMethod "https://eu.api.blizzard.com$c${s}namespace=$e&locale=fr_FR" -Headers @{Authorization="Bearer $t"}}catch{ "ERR $($_.Exception.Response.StatusCode.value__)"} }
function J($l,$o,$n=3000){ $x=$o|ConvertTo-Json -Depth 12 -Compress; if($x.Length -gt $n){$x=$x.Substring(0,$n)}; Write-Host "@@$l $x" }
$r=A '/data/wow/guild/danse-avec-les-loots/roster'
J 'N' $r.members.Count; J 'M' $r.members[0]
foreach($p in 'achievements','activity'){ J "GUILD-$p" (A "/data/wow/guild/danse-avec-les-loots/$p") 2500 }
$c=A '/profile/wow/character/crotte-maul/achievements'
J 'CROTTE' $c 6000
$seen=@{}; $espace='static-forever-eu'
$i=0
foreach($m in $r.members){ $p=$m.character; $s=if($p.slug){$p.slug}else{"$($p.name)-$($p.surname)".ToLower()}
  $a=A "/profile/wow/character/$([Uri]::EscapeDataString($s))/achievements"
  if($a -is [string]){ Write-Host "@@P $s $a"; continue }
  $done=@($a.achievements|?{$_.completed_timestamp})
  foreach($x in $a.achievements){ $seen["$($x.achievement.id)"]=$x.achievement }
  Write-Host "@@P $s lvl=$($p.level) total=$($a.achievements.Count) fini=$($done.Count) crit=$(@($a.achievements|?{$_.criteria.is_completed}).Count) :: $(($done|%{"$($_.achievement.id)@$($_.completed_timestamp)"}) -join ' ')"
}
$h=@($seen.Values)[0].key.href; Write-Host "@@HREF $h"; if($h -match 'namespace=([^&]+)'){$espace=$Matches[1]}
J 'CATIDX' (A '/data/wow/achievement-category/index' $espace) 5000
$ix=A '/data/wow/achievement/index' $espace; J 'IDXN' $ix.achievements.Count
$k=0
foreach($a in $ix.achievements){ $d=A "/data/wow/achievement/$($a.id)" $espace; if($k++ -lt 2){J 'DEFRAW' $d 2500}
 Write-Host "@@D $($a.id)|$($d.name)|$($d.category.id)|$($d.category.name)|$($d.points)|$($d.is_account_wide)|$($d.reward_description)|$($d.description)" }
J 'MEDIA' (A "/data/wow/media/achievement/$($ix.achievements[0].id)" $espace)
