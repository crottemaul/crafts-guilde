$ProgressPreference='SilentlyContinue'
Measure-Command { ./defis_guilde.ps1 -Memoire /tmp/m.json | Out-Host } | % TotalSeconds
$m=Get-Content /tmp/m.json -Raw|ConvertFrom-Json -AsHashtable
"taille $((Get-Item /tmp/m.json).Length)"
$l=[DateTimeOffset]::UtcNow.AddDays(-3).ToUnixTimeMilliseconds()
foreach($p in @($m.persos.Keys)){ foreach($d in @($m.persos[$p].Keys)){ if($m.persos[$p][$d] -gt $l){ $m.persos[$p].Remove($d) } } }
$m|ConvertTo-Json -Depth 5|Set-Content /tmp/m.json
./defis_guilde.ps1 -Memoire /tmp/m.json
$b=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($env:BNET_CLIENT_ID.Trim()):$($env:BNET_CLIENT_SECRET.Trim())"))
$h=@{Authorization="Bearer $((Invoke-RestMethod -Method Post https://oauth.battle.net/token -Headers @{Authorization="Basic $b"} -Body @{grant_type='client_credentials'}).access_token)"}
foreach($s in 'crotte-maul','gouaka-maul','beat-maul','zul-draak','zul-draakar','talen-silverleaf','bam-adebayoo','zaza-patchulia'){ $r=Invoke-RestMethod "https://eu.api.blizzard.com/profile/wow/character/${s}?namespace=profile-forever-eu&locale=fr_FR" -Headers $h; "LOGIN $s $([DateTimeOffset]::FromUnixTimeMilliseconds($r.last_login_timestamp).ToString('MM-dd HH:mm')) UTC $($r.character_class.name) $($r.level)" }
"maintenant $([DateTime]::UtcNow)"
$ids=$m.categories.Keys|?{$m.categories[$_]}
foreach($i in $ids){ $u=@((Invoke-RestMethod "https://eu.api.blizzard.com/data/wow/media/achievement/${i}?namespace=static-forever-eu" -Headers $h -SkipHttpErrorCheck).assets)[0].value; if(!$u){$u=@((Invoke-RestMethod "https://eu.api.blizzard.com/data/wow/media/achievement/${i}?namespace=static-1.60.1_70399-forever-eu" -Headers $h).assets)[0].value}; $q=Invoke-WebRequest $u -SkipHttpErrorCheck; "ICO $($q.StatusCode) $($q.Headers['Content-Type']) $($q.RawContentLength) $u" }
