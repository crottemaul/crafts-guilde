# Annonce sur Discord les défis d'héritage relevés par les membres de la guilde.
# Lancé tout seul par GitHub (.github/workflows/defis.yml), rien à installer.
#
# Principe : à chaque passage, on lit les défis de chaque membre chez Blizzard et on
# les compare à ceux du passage précédent, gardés dans donnees/defis.json.
# Ce qui est nouveau est annoncé. Au premier passage, tout est noté sans rien annoncer.
param(
    [string]$Guilde = 'Danse avec les loots',
    [string]$Region = 'eu',
    [string]$Langue = 'fr_FR',
    [string]$Memoire = (Join-Path $PSScriptRoot 'donnees/defis.json'),
    [int]$JoursMax = 7,    # un défi plus vieux que ça est noté, mais pas annoncé
    [switch]$Essai         # envoie le dernier défi relevé dans la guilde, pour tester le salon
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$urlToken = if ($env:BNET_URL_TOKEN) { $env:BNET_URL_TOKEN } else { 'https://oauth.battle.net/token' }
$urlApi = if ($env:BNET_URL_API) { $env:BNET_URL_API } else { "https://$Region.api.blizzard.com" }
$webhook = "$env:DISCORD_WEBHOOK_DEFIS".Trim()

function Get-CodeHttp($erreur) {
    # Code HTTP de l'erreur (404, 500...), 0 si le serveur n'a pas répondu
    $reponse = $erreur.Exception.Response
    if ($reponse) { return [int]$reponse.StatusCode }
    return 0
}

function Get-Api($chemin, $espace = "profile-forever-$Region") {
    # Renvoie les données, ou $null si la page n'existe pas (404)
    for ($essaiNo = 0; ; $essaiNo++) {
        try {
            return Invoke-RestMethod "$urlApi${chemin}?namespace=$espace&locale=$Langue" -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 30
        }
        catch {
            $code = Get-CodeHttp $_
            if ($code -eq 404) { return $null }
            if (($code -eq 0 -or $code -eq 429 -or $code -ge 500) -and $essaiNo -lt 3) {
                Start-Sleep -Seconds ([Math]::Pow(2, $essaiNo))
                continue
            }
            throw
        }
    }
}

function Stop-Panne($quoi, $erreur) {
    # Blizzard en maintenance : on repassera. Codes refusés : là, il faut agir, donc échec visible.
    $code = Get-CodeHttp $erreur
    Write-Host "$quoi : erreur $code. $($erreur.Exception.Message)"
    if ($code -in 400, 401, 403) { exit 1 }
    exit 0
}

# --- 1. Connexion et liste des membres ---
if (-not ($env:BNET_CLIENT_ID -and $env:BNET_CLIENT_SECRET)) {
    Write-Host 'Il manque les secrets BNET_CLIENT_ID et BNET_CLIENT_SECRET.'
    exit 1
}
if ($webhook -and $webhook -notmatch '^https://(canary\.|ptb\.)?discord(app)?\.com/api/webhooks/\d+/[\w-]+$' -and -not $env:BNET_URL_API) {
    Write-Host 'Le secret DISCORD_WEBHOOK_DEFIS est invalide : il doit commencer par https://discord.com/api/webhooks/'
    exit 1
}
if ($Essai -and -not $webhook) {
    Write-Host "Pas d'essai possible : le secret DISCORD_WEBHOOK_DEFIS n'existe pas encore."
    exit 1
}
try {
    $cle = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($env:BNET_CLIENT_ID.Trim()):$($env:BNET_CLIENT_SECRET.Trim())"))
    $token = (Invoke-RestMethod $urlToken -Method Post -Headers @{ Authorization = "Basic $cle" } -Body @{ grant_type = 'client_credentials' } -TimeoutSec 30).access_token
}
catch { Stop-Panne 'Connexion à Blizzard' $_ }

$slug = ($Guilde.Trim().ToLower() -replace "['’]", '') -replace '\s+', '-'
try { $roster = Get-Api "/data/wow/guild/$([Uri]::EscapeDataString($slug))/roster" }
catch { Stop-Panne 'Liste de la guilde' $_ }
if (-not $roster.members) { Write-Host "Guilde introuvable ou vide : $slug"; exit 0 }

# --- 2. Mémoire du passage précédent ---
# categories : numéro du haut fait -> sa catégorie, ou 0 si ce n'est pas un défi d'héritage
# persos     : numéro du perso -> ses défis relevés et leur date
$avant = @{}
$categories = @{}
$premier = -not (Test-Path $Memoire)
if (-not $premier) {
    $lu = Get-Content $Memoire -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    $avant = $lu.persos
    $categories = $lu.categories
}

$fiches = @{}
function Get-Fiche($id) {
    # Nom, description et catégorie d'un défi, dans la langue choisie
    if (-not $fiches.ContainsKey($id)) { $fiches[$id] = Get-Api "/data/wow/achievement/$id" $espaceJeu }
    return $fiches[$id]
}

function Test-Heritage($id) {
    # Un défi d'héritage rapporte « 1 point d'héritage ». Les explorations de zones, non.
    if (-not $categories.ContainsKey($id)) {
        $fiche = Get-Fiche $id
        if (-not $fiche) { return $false }
        $categories[$id] = if ($fiche.reward_description -match 'h[ée]ritage|legacy') { [long]$fiche.category.id } else { [long]0 }
    }
    return $categories[$id] -ne 0
}

# --- 3. Défis de chaque membre ---
$espaceJeu = "static-forever-$Region"
$apres = @{}      # ce qu'on gardera en mémoire
$membres = @{}
$illisibles = 0
foreach ($membre in $roster.members) {
    $perso = $membre.character
    $id = [string]$perso.id
    $nom = "$($perso.name) $($perso.surname)".Trim()
    $slugPerso = if ($perso.slug) { $perso.slug } else { $nom.ToLower() -replace '\s+', '-' }
    $membres[$id] = @{ Nom = $nom; Adresse = "/profile/wow/character/$([Uri]::EscapeDataString($slugPerso))"; Classe = [int]$perso.playable_class.id; Niveau = [int]$perso.level }
    if ($avant[$id]) { $apres[$id] = $avant[$id].Clone() }
    try {
        $liste = Get-Api "$($membres[$id].Adresse)/achievements"
        if (-not $liste) { $illisibles++; continue }   # profil privé, ou perso trop bas niveau
        $faits = @{}
        foreach ($h in $liste.achievements) {
            if (-not $h.completed_timestamp) { continue }
            # L'adresse fournie par Blizzard contient la bonne version du catalogue
            if ("$($h.achievement.key.href)" -match 'namespace=([^&]+)') { $espaceJeu = $Matches[1] }
            if (Test-Heritage ([string]$h.id)) { $faits[[string]$h.id] = [long]$h.completed_timestamp }
        }
        if (-not $apres[$id]) { $apres[$id] = @{} }
        foreach ($d in $faits.Keys) { $apres[$id][$d] = $faits[$d] }
    }
    catch {
        # Perso illisible cette fois : on garde ce qu'on savait de lui
        Write-Host "$nom : lecture impossible (erreur $(Get-CodeHttp $_))"
        $illisibles++
    }
}
Write-Host "$($membres.Count) membres, $illisibles profils illisibles, $(@($categories.Values | Where-Object { $_ }).Count) défis différents déjà relevés dans la guilde."

# --- 4. Qu'est-ce qui est nouveau ? ---
# Les défis sont liés au compte : un défi relevé apparaît aussi sur les rerolls, à la
# même date. Classes et métiers se montent seul : deux persos qui y ont les mêmes
# dates sont au même joueur. Un raid, lui, donne la même date à toute l'équipe.
$enSolo = @(15577..15585) + @(15587..15592)
$comptes = @{}
function Test-MemeJoueur($a, $b) {
    if ($a -eq $b) { return $true }
    $paire = (@($a, $b) | Sort-Object) -join '-'
    if (-not $comptes.ContainsKey($paire)) {
        $solo = $false
        $pareil = $true
        foreach ($d in $apres[$a].Keys) {
            if (-not $apres[$b].ContainsKey($d)) { continue }
            if ($apres[$a][$d] -ne $apres[$b][$d]) { $pareil = $false; break }
            if ($categories[$d] -in $enSolo) { $solo = $true }
        }
        $comptes[$paire] = $pareil -and $solo
    }
    return $comptes[$paire]
}

$classeDe = @{ 15577 = 11; 15578 = 3; 15579 = 8; 15580 = 2; 15581 = 5; 15582 = 4; 15583 = 7; 15584 = 9; 15585 = 1 }   # catégorie -> classe
function Select-Auteur($persos, $defi, $date) {
    # Parmi les persos d'un même joueur, lequel a relevé le défi ?
    $classe = $classeDe[[int]$categories[$defi]]
    if ($classe) {
        $bons = @($persos | Where-Object { $membres[$_].Classe -eq $classe })
        if ($bons) { $persos = $bons }
    }
    if (@($persos).Count -gt 1) {
        # Rangs, raids et quêtes de haut niveau : le perso le plus haut niveau.
        # Sinon, le premier à s'être déconnecté après le défi.
        $hautNiveau = [int]$categories[$defi] -in 15594, 15596, 15597
        $dates = @{}
        foreach ($p in $persos) {
            try { $dates[$p] = [long](Get-Api $membres[$p].Adresse).last_login_timestamp } catch { $dates[$p] = 0 }
        }
        $persos = @($persos | Sort-Object { if ($hautNiveau) { - $membres[$_].Niveau } else { 0 } }, { if ($dates[$_] -ge $date) { $dates[$_] } else { [long]::MaxValue } }, { - $membres[$_].Niveau }, { [long]$_ })
    }
    return @($persos)[0]
}

$limite = [DateTimeOffset]::UtcNow.AddDays(-$JoursMax).ToUnixTimeMilliseconds()
$nouveaux = @()
if ($Essai) {
    # Le défi le plus récent de toute la guilde
    $nouveaux = @(foreach ($p in $apres.Keys) { foreach ($d in $apres[$p].Keys) { [pscustomobject]@{ Perso = $p; Defi = $d; Date = $apres[$p][$d] } } })
    $dernier = @($nouveaux | Sort-Object Date -Descending)[0]
    $nouveaux = @($nouveaux | Where-Object { $_.Defi -eq $dernier.Defi -and $_.Date -eq $dernier.Date })
}
elseif (-not $premier) {
    $nouveaux = @(foreach ($p in $apres.Keys) {
        if (-not $avant.ContainsKey($p)) { continue }   # nouveau membre : ses anciens défis ne sont pas annoncés
        foreach ($d in $apres[$p].Keys) {
            $date = $apres[$p][$d]
            if ($avant[$p].ContainsKey($d) -or $date -lt $limite) { continue }
            # Déjà vu sur un autre perso du même joueur : c'est un reroll qui se met à jour
            $dejaVu = @($avant.Keys | Where-Object { $apres.ContainsKey($_) -and $avant[$_][$d] -eq $date -and (Test-MemeJoueur $p $_) })
            if (-not $dejaVu) { [pscustomobject]@{ Perso = $p; Defi = $d; Date = $date } }
        }
    })
}

# Un seul perso par joueur
$faits = @()
foreach ($groupe in ($nouveaux | Group-Object Defi, Date)) {
    $reste = @($groupe.Group.Perso | Sort-Object { [long]$_ })
    while ($reste) {
        $chef = $reste[0]
        $joueur = @($reste | Where-Object { Test-MemeJoueur $chef $_ })
        $reste = @($reste | Where-Object { $_ -notin $joueur })
        $defi = $groupe.Group[0].Defi
        $date = $groupe.Group[0].Date
        $faits += [pscustomobject]@{ Joueur = $joueur; Auteur = Select-Auteur $joueur $defi $date; Defi = $defi; Date = $date }
    }
}
# Certains défis existent en double (version normale et version Extrême) et tombent ensemble
$faits = @($faits | Sort-Object { [int]$_.Defi } | Group-Object { $f = Get-Fiche $_.Defi; "$($_.Date)|$(($_.Joueur | Sort-Object) -join ',')|$($f.category.id)|$($f.description)" } |
    ForEach-Object { $g = $_.Group; Add-Member -InputObject $g[0] -NotePropertyName Tous -NotePropertyValue @($g.Defi) -PassThru })

# --- 5. Annonces ---
# Un même défi relevé en équipe (à 10 minutes près) donne un seul message
$annonces = @()
foreach ($f in ($faits | Sort-Object Date, { [int]$_.Defi })) {
    $a = $annonces | Where-Object { $_.Defi -eq $f.Defi -and $f.Date - $_.Date -le 600000 } | Select-Object -First 1
    if ($a) { $a.Faits += $f } else { $annonces += [pscustomobject]@{ Defi = $f.Defi; Date = $f.Date; Faits = @($f) } }
}

$couleurs = @{ 1 = 0xC69B6D; 2 = 0xF48CBA; 3 = 0xAAD372; 4 = 0xFFF468; 5 = 0xFFFFFF; 7 = 0x0070DD; 8 = 0x3FC7EB; 9 = 0x8788EE; 11 = 0xFF7C0A }

function Get-Message($annonce) {
    $fiche = Get-Fiche $annonce.Defi
    $noms = @($annonce.Faits | ForEach-Object { "**$($membres[$_.Auteur].Nom)**" } | Sort-Object -Unique)
    $qui = if ($noms.Count -gt 1) { "$($noms[0..($noms.Count - 2)] -join ', ') et $($noms[-1]) ont" } else { "$($noms[0]) a" }
    $texte = "🏆 $qui relevé le défi d'héritage **$($fiche.name)** !"
    if ($Essai) { $texte = "🔧 Essai. $texte" }
    $auteur = $membres[$annonce.Faits[0].Auteur]
    $encadre = @{
        description = "$($fiche.description)`n-# <t:$([long]($annonce.Date / 1000)):R>"   # Discord affiche « il y a 2 heures »
        color       = [int]$couleurs[$auteur.Classe]
    }
    try {
        $icone = [string]@((Get-Api "/data/wow/media/achievement/$($annonce.Defi)" $espaceJeu).assets | Where-Object key -eq 'icon')[0].value
        if ($icone -match '^https://') { $encadre.thumbnail = @{ url = $icone } }
    }
    catch { }   # sans icône, l'annonce part quand même
    return @{ content = $texte; embeds = @($encadre); allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Depth 6
}

function Send-Discord($json) {
    for ($essaiNo = 0; ; $essaiNo++) {
        try {
            [void](Invoke-RestMethod $webhook -Method Post -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 30)
            return
        }
        catch {
            $code = Get-CodeHttp $_
            if (($code -ne 429 -and $code -lt 500) -or $essaiNo -ge 3) { throw "Discord a refusé l'envoi (erreur $code)." }
            Start-Sleep -Seconds (5 * ($essaiNo + 1))
        }
    }
}

$echec = $false
foreach ($annonce in $annonces) {
    $message = Get-Message $annonce
    Write-Host ($message | ConvertFrom-Json).content
    if (-not $webhook) { continue }
    try {
        Send-Discord $message
        Start-Sleep -Seconds 1
    }
    catch {
        Write-Host $_.Exception.Message
        $echec = $true
        # Pas annoncé : on l'oublie, pour réessayer au prochain passage
        foreach ($f in $annonce.Faits) { foreach ($p in $f.Joueur) { foreach ($d in $f.Tous) { if (-not ($avant[$p] -and $avant[$p].ContainsKey($d))) { $apres[$p].Remove($d) } } } }
    }
}
if ($premier -and -not $Essai) { Write-Host 'Premier passage : les défis déjà relevés sont notés, seuls les prochains seront annoncés.' }
elseif (-not $annonces) { Write-Host 'Aucun nouveau défi.' }
elseif (-not $webhook) { Write-Host "Rien n'a été envoyé : le secret DISCORD_WEBHOOK_DEFIS n'existe pas encore." }

# --- 6. Mémoire pour le prochain passage ---
if (-not $Essai) {
    # Toujours dans le même ordre : sans nouveauté, le fichier reste identique
    $trie = [ordered]@{ categories = [ordered]@{}; persos = [ordered]@{} }
    foreach ($c in ($categories.Keys | Sort-Object { [int]$_ })) { $trie.categories[$c] = $categories[$c] }
    foreach ($p in ($apres.Keys | Sort-Object { [long]$_ })) {
        $trie.persos[$p] = [ordered]@{}
        foreach ($d in ($apres[$p].Keys | Sort-Object { [int]$_ })) { $trie.persos[$p][$d] = $apres[$p][$d] }
    }
    New-Item -ItemType Directory -Force (Split-Path $Memoire) | Out-Null
    [IO.File]::WriteAllText($Memoire, ($trie | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}
if ($echec) { exit 1 }
exit 0
