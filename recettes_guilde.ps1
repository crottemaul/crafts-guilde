# Liste les recettes connues par les membres d'une guilde WoW Forever.
# Fonctionne avec le PowerShell fourni avec Windows, rien a installer.
#
#   powershell -ExecutionPolicy Bypass -File .\recettes_guilde.ps1 -Guilde "Nom" -Cherche "lunaire"
#
# Pour Discord : ajouter -Apercu (test sans envoi) ou -Discord (publication).
# Pour le mini-site : ajouter -Site (crafts_guilde.html doit etre a cote du script).
# Les crafts affiches sur Discord sont ceux du fichier crafts_utiles.txt, place a cote.
#
# Les codes Battle.net sont demandes une seule fois. Ajouter -Oublier pour en changer.
# Resultat : recettes_guilde.csv, cree a cote de ce script.
param(
    [string]$Guilde,
    [string]$Cherche,
    [ValidateSet('eu', 'us', 'kr', 'tw')][string]$Region = 'eu',
    [string]$Langue = 'fr_FR',
    [switch]$Apercu,   # montre ce qui serait publie sur Discord, sans rien envoyer
    [switch]$Discord,  # publie les crafts de crafts_utiles.txt sur Discord
    [switch]$Site,     # met a jour les donnees du mini-site crafts_guilde.html
    [switch]$Encadre,  # avec -Discord : encadres colores, mais texte plus petit
    [switch]$Oublier   # efface les codes et le webhook enregistres, puis les redemande
)

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$urlToken = if ($env:BNET_URL_TOKEN) { $env:BNET_URL_TOKEN } else { 'https://oauth.battle.net/token' }
$urlApi = if ($env:BNET_URL_API) { $env:BNET_URL_API } else { "https://$Region.api.blizzard.com" }

function Get-CodeHttp($erreur) {
    # Retrouve le code HTTP (404, 401...) dans l'erreur, 0 si pas de reponse
    $e = $erreur.Exception
    while ($e) {
        if ($e -is [Net.WebException] -and $e.Response) { return [int]$e.Response.StatusCode }
        $e = $e.InnerException
    }
    return 0
}

function Get-Token($id, $secret) {
    # Echange l'identifiant de l'application contre un token temporaire (24 h)
    $web = New-Object Net.WebClient
    $code = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${id}:$secret"))
    $web.Headers['Authorization'] = "Basic $code"
    $web.Headers['Content-Type'] = 'application/x-www-form-urlencoded'
    return ($web.UploadString($urlToken, 'grant_type=client_credentials') | ConvertFrom-Json).access_token
}

function Get-Api($chemin, $espace = "profile-forever-$Region", $locale = $Langue) {
    # Appelle l'API. Renvoie les donnees, ou $null si la page n'existe pas (404)
    for ($essai = 0; ; $essai++) {
        try {
            $web = New-Object Net.WebClient
            $web.Encoding = [Text.Encoding]::UTF8   # sinon les accents sont abimes
            $web.Headers['Authorization'] = "Bearer $token"
            $url = "$urlApi${chemin}?namespace=$espace&locale=$locale"
            return $web.DownloadString($url) | ConvertFrom-Json
        }
        catch {
            $code = Get-CodeHttp $_
            if ($code -eq 404) { return $null }
            # 429 = trop de requetes, 5xx = souci cote Blizzard : on patiente
            if (($code -eq 429 -or $code -ge 500) -and $essai -lt 3) {
                Start-Sleep -Seconds ([Math]::Pow(2, $essai))
                continue
            }
            throw
        }
    }
}

# --- 1. Connexion ---
if (-not $Guilde) { $Guilde = Read-Host 'Nom de la guilde' }
# Les codes sont gardes dans ton profil Windows, chiffres par Windows (DPAPI) :
# seul ton compte, sur ce PC, peut les relire.
# Sur GitHub, les codes viennent du coffre "Secrets" et rien n'est enregistre ici.
$dossier = if ($env:RECETTES_DOSSIER) { $env:RECETTES_DOSSIER } else { Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'RecettesGuilde' }
New-Item -ItemType Directory -Force $dossier | Out-Null
$fichierCodes = Join-Path $dossier 'codes.xml'
$fichierWebhook = Join-Path $dossier 'webhook.xml'
$fichierMessages = Join-Path $dossier 'messages.json'
if ($Oublier -and (Test-Path $dossier)) {
    Remove-Item $fichierCodes, $fichierWebhook -ErrorAction SilentlyContinue
    Write-Host 'Codes enregistres effaces.'
}

$token = $null
if ($env:BNET_CLIENT_ID -and $env:BNET_CLIENT_SECRET) {
    try { $token = Get-Token $env:BNET_CLIENT_ID.Trim() $env:BNET_CLIENT_SECRET.Trim() }
    catch {
        Write-Host "Connexion refusee (code $(Get-CodeHttp $_)) : verifie les secrets BNET_CLIENT_ID et BNET_CLIENT_SECRET." -ForegroundColor Red
        exit 1
    }
}
elseif ($env:GITHUB_ACTIONS) {
    Write-Host 'Il manque les secrets BNET_CLIENT_ID et BNET_CLIENT_SECRET dans les reglages GitHub.' -ForegroundColor Red
    exit 1
}
elseif (Test-Path $fichierCodes) {
    try {
        $codes = Import-Clixml $fichierCodes
        $token = Get-Token $codes.UserName $codes.GetNetworkCredential().Password.Trim()
    }
    catch {
        $code = Get-CodeHttp $_
        # 400/401 = codes refuses, 0 avec un fichier illisible = fichier abime : on redemande
        if ($codes -and $code -notin 400, 401) {
            Write-Host "Blizzard ne repond pas (code $code). Reessaie plus tard." -ForegroundColor Red
            exit 1
        }
        Write-Host 'Les codes enregistres ne marchent plus, saisis-les a nouveau.' -ForegroundColor Yellow
    }
}
if (-not $token) {
    $id = (Read-Host 'Client ID').Trim()
    $secret = Read-Host 'Client Secret' -AsSecureString
    $codes = New-Object Management.Automation.PSCredential($id, $secret)
    try { $token = Get-Token $id $codes.GetNetworkCredential().Password.Trim() }
    catch {
        Write-Host "Connexion refusee (code $(Get-CodeHttp $_)) : verifie le Client ID et le Secret." -ForegroundColor Red
        exit 1
    }
    # Enregistres seulement apres une connexion reussie
    $codes | Export-Clixml $fichierCodes
    Write-Host 'Codes enregistres : ils ne seront plus demandes.' -ForegroundColor Green
}

# --- 2. Membres de la guilde ---
# "Kael's Chosen" devient "kaels-chosen", le format utilise dans l'adresse
$slug = ($Guilde.Trim().ToLower() -replace "['$([char]0x2019)]", '') -replace '\s+', '-'
$roster = Get-Api "/data/wow/guild/$([Uri]::EscapeDataString($slug))/roster"
if (-not $roster) {
    Write-Host "Guilde introuvable : '$slug' ($Region). Verifie l'orthographe." -ForegroundColor Red
    exit 1
}
$persos = @($roster.members | ForEach-Object { $_.character })
Write-Host "$($persos.Count) membres trouves, lecture des metiers..."

# --- 3. Recettes de chaque membre ---
$lignes = New-Object Collections.Generic.List[object]
$inaccessibles = @()
$sansRecette = @()
$metiersVus = @{}
$classes = @{}
$niveauxPersos = @{}
$n = 0
foreach ($perso in $persos) {
    $n++
    $nom = "$($perso.name) $($perso.surname)".Trim()
    Write-Progress -Activity 'Lecture des metiers' -Status "$nom ($n/$($persos.Count))" -PercentComplete (100 * $n / $persos.Count)
    $slugPerso = if ($perso.slug) { $perso.slug } else { $nom.ToLower() -replace '\s+', '-' }
    $donnees = Get-Api "/profile/wow/character/$([Uri]::EscapeDataString($slugPerso))/professions"
    if ($null -eq $donnees) { $inaccessibles += $nom; continue }
    # Classe (couleur du pseudo) et niveau : dans la liste de la guilde, sinon sur le profil
    $classe = $perso.playable_class.id
    $niveauPerso = $perso.level
    if ($Site -and -not ($classe -and $niveauPerso)) {
        $profil = Get-Api "/profile/wow/character/$([Uri]::EscapeDataString($slugPerso))"
        if (-not $classe) { $classe = $profil.character_class.id }
        if (-not $niveauPerso) { $niveauPerso = $profil.level }
    }
    $classes[$nom] = [int]$classe
    $niveauxPersos[$nom] = [int]$niveauPerso

    $avant = $lignes.Count
    foreach ($metier in @($donnees.primaries) + @($donnees.secondaries)) {
        if (-not $metier) { continue }
        $metiersVus[[string]$metier.profession.id] = $metier.profession
        foreach ($palier in @($metier) + @($metier.tiers)) {
            if (-not $palier) { continue }
            foreach ($recette in $palier.known_recipes) {
                $lignes.Add([pscustomobject]@{
                    Personnage   = $nom
                    Metier       = $metier.profession.name
                    IdMetier     = [string]$metier.profession.id
                    Niveau       = $palier.skill_points
                    'ID recette' = $recette.id
                    Recette      = $recette.name
                    'Nom anglais' = $recette.name
                })
            }
        }
    }
    if ($lignes.Count -eq $avant) { $sansRecette += $nom }
}
Write-Progress -Activity 'Lecture des metiers' -Completed

# --- 4. Noms dans la langue choisie ---
# Les fiches des persos donnent les noms en anglais. Le catalogue du jeu, lui,
# est traduit : on y cherche le nom de chaque recette grace a son ID.
$nomsRecettes = @{}
$nomsMetiers = @{}
$rangs = 'Skinning', 'Herbalism', 'Mining', 'Fishing', 'Disenchant'   # des competences, pas des crafts
$soucis = @()
foreach ($idMetier in @($metiersVus.Keys)) {
    # L'adresse fournie par Blizzard contient le bon "namespace" du catalogue
    $espace = "static-forever-$Region"
    if ("$($metiersVus[$idMetier].key.href)" -match 'namespace=([^&]+)') { $espace = $Matches[1] }
    try {
        $fiche = Get-Api "/data/wow/profession/$idMetier" $espace
        if ($fiche.name) { $nomsMetiers[$idMetier] = $fiche.name }
        foreach ($palier in $fiche.skill_tiers) {
            $catalogue = Get-Api "/data/wow/profession/$idMetier/skill-tier/$($palier.id)" $espace
            foreach ($categorie in $catalogue.categories) {
                foreach ($recette in $categorie.recipes) {
                    if ($recette.name) { $nomsRecettes[[string]$recette.id] = $recette.name }
                }
            }
        }
    }
    catch { $soucis += "$($metiersVus[$idMetier].name) (code $(Get-CodeHttp $_))" }
}
foreach ($l in $lignes) {
    $traduit = $nomsRecettes[[string]$l.'ID recette']
    if ($traduit) { $l.Recette = $traduit }
    if ($nomsMetiers[$l.IdMetier]) { $l.Metier = $nomsMetiers[$l.IdMetier] }
}
$traduites = @($lignes | Where-Object { $_.Recette -cne $_.'Nom anglais' }).Count
Write-Host "$traduites lignes traduites sur $($lignes.Count)"
if ($soucis) { Write-Host "Catalogue illisible : $($soucis -join ', ')" -ForegroundColor Yellow }

# --- 5. Resultat ---
# UTF-8 avec BOM et ';' : pour qu'Excel en francais affiche bien accents et colonnes
$fichier = Join-Path $PSScriptRoot 'recettes_guilde.csv'
$csv = @($lignes | Sort-Object Metier, Recette, Personnage |
    Select-Object Personnage, Metier, Niveau, 'ID recette', Recette, 'Nom anglais' | ConvertTo-Csv -Delimiter ';' -NoTypeInformation)
try {
    [IO.File]::WriteAllLines($fichier, [string[]]$csv, (New-Object Text.UTF8Encoding($true)))
    Write-Host "$($lignes.Count) lignes ecrites dans $fichier" -ForegroundColor Green
}
catch { Write-Host "Impossible d'ecrire $fichier : ferme-le dans Excel puis relance." -ForegroundColor Red }
if ($sansRecette) { Write-Host "Sans recette ($($sansRecette.Count)) : $($sansRecette -join ', ')" }
if ($inaccessibles) { Write-Host "Profil inaccessible ($($inaccessibles.Count)) : $($inaccessibles -join ', ')" -ForegroundColor Yellow }

if ($Cherche) {
    # Recherche en francais ou en anglais, sans tenir compte des majuscules ni des accents
    $comparer = [Globalization.CultureInfo]::InvariantCulture.CompareInfo
    $options = [Globalization.CompareOptions]'IgnoreCase, IgnoreNonSpace'
    $trouves = @($lignes | Where-Object { $comparer.IndexOf("$($_.Recette) | $($_.'Nom anglais')", $Cherche, $options) -ge 0 })
    Write-Host "`nQui connait '$Cherche' ?"
    foreach ($l in ($trouves | Sort-Object Recette, Personnage)) {
        Write-Host "  $($l.Recette) : $($l.Personnage) ($($l.Metier))"
    }
    if (-not $trouves) { Write-Host '  Personne parmi les profils lisibles.' }
}

if (-not ($Apercu -or $Discord -or $Site)) { exit 0 }

# --- 6. Selection des crafts utiles ---
function Get-Cle($texte) {
    # "Etoffe  Lunaire" et "etoffe lunaire" (avec ou sans accents) donnent la meme cle
    $t = "$texte".Replace([string][char]0x2019, "'").Trim().ToLowerInvariant().Normalize('FormD')
    return (($t -replace '\p{Mn}', '') -replace '\s+', ' ')
}

$fichierListe = Join-Path $PSScriptRoot 'crafts_utiles.txt'
if (-not (Test-Path $fichierListe)) {
    Write-Host "Fichier introuvable : $fichierListe" -ForegroundColor Red
    exit 1
}

# Index des recettes connues : par ID, par nom francais et par nom anglais
$parRecette = @{}
$index = @{}
foreach ($l in $lignes) {
    $idRecette = [string]$l.'ID recette'
    if (-not $parRecette.ContainsKey($idRecette)) {
        $parRecette[$idRecette] = New-Object Collections.Generic.List[object]
        foreach ($cle in $idRecette, (Get-Cle $l.Recette), (Get-Cle $l.'Nom anglais')) {
            if (-not $index.ContainsKey($cle)) { $index[$cle] = $idRecette }
        }
    }
    $parRecette[$idRecette].Add($l)
}

function Get-Json($texte) { return (ConvertTo-Json ([string]$texte) -Compress).Replace('<', '\u003c') }

# Fiche de chaque craft : lie ou non, et contenu de l'infobulle. Les reponses de
# Blizzard sont gardees 14 jours : sinon, le site ferait 2000 appels a chaque fois.
# Format : "0", "1" ou "?" (lie quand ramasse), suivi de l'infobulle en JSON.
$utf8 = New-Object Text.UTF8Encoding($false)
$fichierFiches = Join-Path $dossier 'fiches.json'
$fiches = @{}
if (Test-Path $fichierFiches) {
    ([IO.File]::ReadAllText($fichierFiches, $utf8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $fiches[$_.Name] = $_.Value }
}
$jour = [int][Math]::Floor((Get-Date).ToUniversalTime().Subtract([datetime]'1970-01-01').TotalDays)
if (-not $fiches['jour'] -or $jour - $fiches['jour'] -gt 14) { $fiches = @{ jour = $jour } }
function Save-Table($table, $chemin) {
    # Toujours dans le meme ordre : sans changement, le fichier reste identique
    $trie = [ordered]@{}
    foreach ($cle in ($table.Keys | Sort-Object)) { $trie[[string]$cle] = $table[$cle] }
    [IO.File]::WriteAllText($chemin, ($trie | ConvertTo-Json), $utf8)
}
function Save-Fiches { Save-Table $fiches $fichierFiches }

function Get-Infobulle($recette, $objet) {
    # Reprend les lignes dans l'ordre du jeu : [couleur, texte de gauche, texte de droite]
    $l = New-Object Collections.Generic.List[string]
    function Add-Ligne($couleur, $gauche, $droite) {
        if ($gauche -or $droite) { $l.Add("[$(Get-Json $couleur),$(Get-Json $gauche),$(Get-Json $droite)]") }
    }
    $p = $objet.preview_item
    $nom = $recette.name
    if ($p) {
        $nom = if ($p.name) { $p.name } else { $objet.name }
        Add-Ligne '' $p.binding.name
        Add-Ligne '' $p.unique_equipped
        Add-Ligne '' $p.container_slots.display_string
        if ($p.inventory_type.type -and $p.inventory_type.type -ne 'NON_EQUIP') { Add-Ligne '' $p.inventory_type.name $p.item_subclass.name }
        Add-Ligne '' $p.weapon.damage.display_string $p.weapon.attack_speed.display_string
        Add-Ligne '' $p.weapon.dps.display_string
        Add-Ligne '' $p.armor.display.display_string
        Add-Ligne '' $p.shield_block.display.display_string
        foreach ($stat in $p.stats) { if (-not $stat.is_equip_bonus) { Add-Ligne '' $stat.display.display_string } }
        Add-Ligne '' $p.durability.display_string
        Add-Ligne '' $p.requirements.playable_classes.display_string
        Add-Ligne '' $p.requirements.level.display_string
        Add-Ligne '' $p.requirements.skill.display_string
        foreach ($stat in $p.stats) { if ($stat.is_equip_bonus) { Add-Ligne 'vert' $stat.display.display_string } }
        foreach ($sort in $p.spells) { Add-Ligne 'vert' $sort.description }
        Add-Ligne 'jaune' $p.set.display_string
        if ($p.description) { Add-Ligne 'jaune' "`"$($p.description)`"" }
    }
    if (-not $l.Count) { Add-Ligne 'vert' $recette.description }   # les enchantements
    $composants = foreach ($c in $recette.reagents) { if ($c.reagent.name) { "[$(Get-Json $c.reagent.name),$([int]$c.quantity),$([int]$c.reagent.id)]" } }
    $quantite = [Math]::Max([int]$recette.crafted_quantity.value, [int]$recette.crafted_quantity.maximum)
    return "{`"n`":$(Get-Json $nom),`"q`":$(Get-Json $p.quality.type),`"k`":$quantite,`"v`":$([long]$p.sell_price.value),`"l`":[$($l -join ',')],`"r`":[$(@($composants) -join ',')]}"
}

$recettesLues = @{}
function Get-Recette($idRecette, $espace) {
    # La fiche, l'icone et le lien ont besoin de la meme page : on ne la demande qu'une fois
    if (-not $recettesLues.ContainsKey($idRecette)) { $recettesLues[$idRecette] = Get-Api "/data/wow/recipe/$idRecette" $espace }
    return $recettesLues[$idRecette]
}

function Get-Fiche($idMetier, $idRecette) {
    # Les anciennes fiches n'ont pas le numero des composants : on les relit une fois, sans les perdre si ca echoue
    $ancienne = $fiches[$idRecette]
    if ($ancienne -and $ancienne -notmatch '"r":\[\["(?:\\.|[^"\\])*",\d+\]') { return $ancienne }
    $secours = if ($ancienne) { $ancienne } else { '?' }
    $espace = "static-forever-$Region"
    if ("$($metiersVus[$idMetier].key.href)" -match 'namespace=([^&]+)') { $espace = $Matches[1] }
    try {
        $recette = Get-Recette $idRecette $espace
        if (-not $recette) { return $secours }
        $objet = $null
        $lie = '?'
        if ($recette.crafted_item.id) {
            $objet = Get-Api "/data/wow/item/$($recette.crafted_item.id)" $espace
            if ($objet) { $lie = [string][int]($objet.preview_item.binding.type -eq 'ON_ACQUIRE') }
        }
        $fiche = $lie + (Get-Infobulle $recette $objet)
        if ($objet -or -not $recette.crafted_item.id) { $fiches[$idRecette] = $fiche }
        elseif ($ancienne) { return $ancienne }
        return $fiche
    }
    catch { return $secours }
}

# Icones : le nom de l'image de chaque craft, et les images elles-memes, sont
# telecharges une seule fois puis gardes dans le dossier RecettesGuilde.
$fichierIcones = Join-Path $dossier 'icones.json'
$dossierIcones = Join-Path $dossier 'icones'
$icones = @{}
if (Test-Path $fichierIcones) {
    ([IO.File]::ReadAllText($fichierIcones, $utf8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $icones[$_.Name] = $_.Value }
}
function Save-Icones { Save-Table $icones $fichierIcones }

# Premier lancement : si donnees_depart.json est a cote du script, on y reprend les
# fiches et les icones deja telechargees au lieu de tout redemander a Blizzard.
$fichierDepart = Join-Path $PSScriptRoot 'donnees_depart.json'
if (-not (Test-Path $fichierFiches) -and (Test-Path $fichierDepart)) {
    New-Item -ItemType Directory -Force $dossierIcones | Out-Null
    $partie = ''
    $lies = @{}
    foreach ($ligne in [IO.File]::ReadLines($fichierDepart, $utf8)) {
        if ($ligne -match '^"(crafts|fiches|icones|images)":') { $partie = $Matches[1] }
        if ($partie -eq 'crafts' -and $ligne -match '^\[(\d+),.*,([01]|null),\[[\d,]*\]\]') {
            $lies[$Matches[1]] = if ($Matches[2] -eq 'null') { '?' } else { $Matches[2] }
        }
        elseif ($partie -eq 'fiches' -and $ligne -match '^"(\d+)":(\{.*\]\})[,}]*$') {
            if ($lies[$Matches[1]]) { $fiches[$Matches[1]] = $lies[$Matches[1]] + $Matches[2] }
        }
        elseif ($partie -eq 'icones') {
            foreach ($m in [regex]::Matches($ligne, '"(\d+)":"([\w-]+)"')) { $icones[$m.Groups[1].Value] = $m.Groups[2].Value }
        }
        elseif ($partie -eq 'images' -and $ligne -match '^"([\w-]+)":"([\w+/=]+)"') {
            [IO.File]::WriteAllBytes((Join-Path $dossierIcones "$($Matches[1]).jpg"), [Convert]::FromBase64String($Matches[2]))
        }
    }
    Save-Fiches
    Save-Icones
    Write-Host "Donnees de depart reprises : $($fiches.Count - 1) fiches, $($icones.Count) icones."
}

function Get-AdresseIcone($chemin, $espace) {
    $media = Get-Api $chemin $espace
    return [string](@($media.assets | Where-Object { $_.key -eq 'icon' })[0].value)
}

function Save-Image($adresse) {
    # Telecharge une icone. Renvoie son nom (sans .jpg), ou '' si elle est introuvable
    if ($adresse -notmatch '^https://render\.worldofwarcraft\.com/' -and -not $env:BNET_URL_API) { return '' }
    if ($adresse -notmatch '/([\w-]+)\.jpg$') { return '' }
    $nom = $Matches[1]
    $image = Join-Path $dossierIcones "$nom.jpg"
    if (-not (Test-Path $image)) {
        # Certaines images recentes manquent a l'adresse donnee : on essaie aussi l'adresse generale
        foreach ($essai in $adresse, "https://render.worldofwarcraft.com/us/icons/56/$nom.jpg") {
            try {
                $octets = (New-Object Net.WebClient).DownloadData($essai)
                if ($octets.Length -gt 100 -and $octets[0] -eq 0xFF -and $octets[1] -eq 0xD8) {   # bien un JPEG
                    [IO.File]::WriteAllBytes($image, $octets)
                    break
                }
            }
            catch { }
        }
    }
    if (-not (Test-Path $image)) { return '' }
    return $nom
}

function Get-Icone($idMetier, $idRecette) {
    # Renvoie le nom de l'image (sans .jpg), ou '' si Blizzard ne la fournit pas
    $nom = $icones[$idRecette]
    if ($nom -and (Test-Path (Join-Path $dossierIcones "$nom.jpg"))) { return $nom }
    $espace = "static-forever-$Region"
    if ("$($metiersVus[$idMetier].key.href)" -match 'namespace=([^&]+)') { $espace = $Matches[1] }
    try {
        # L'icone de l'objet fabrique, sinon celle de la recette (enchantements)
        $adresse = ''
        $idObjet = (Get-Recette $idRecette $espace).crafted_item.id
        if ($idObjet) { $adresse = Get-AdresseIcone "/data/wow/media/item/$idObjet" $espace }
        if (-not $adresse) { $adresse = Get-AdresseIcone "/data/wow/media/recipe/$idRecette" $espace }
    }
    catch { return '' }
    $nom = Save-Image $adresse
    if ($nom) { $icones[$idRecette] = $nom }
    return $nom
}

# Icones des metiers, pour les anneaux du bas de page : celle que donne Blizzard,
# sinon l'image classique du jeu, dont le nom est connu.
$imagesMetiers = @{
    '171' = 'trade_alchemy'; '164' = 'trade_blacksmithing'; '333' = 'trade_engraving'; '202' = 'trade_engineering'
    '165' = 'inv_misc_armorkit_17'; '197' = 'trade_tailoring'; '185' = 'inv_misc_food_15'; '129' = 'spell_holy_sealofsacrifice'
    '186' = 'trade_mining'; '182' = 'trade_herbalism'; '356' = 'trade_fishing'; '393' = 'inv_misc_pelt_wolf_01'
}
function Get-IconeMetier($idMetier) {
    $cle = "metier-$idMetier"
    $nom = $icones[$cle]
    if ($nom -and (Test-Path (Join-Path $dossierIcones "$nom.jpg"))) { return $nom }
    $espace = "static-forever-$Region"
    if ("$($metiersVus[$idMetier].key.href)" -match 'namespace=([^&]+)') { $espace = $Matches[1] }
    $nom = ''
    try { $nom = Save-Image (Get-AdresseIcone "/data/wow/media/profession/$idMetier" $espace) } catch { }
    $origine = 'Blizzard'
    if (-not $nom -and $imagesMetiers[$idMetier]) {
        $nom = Save-Image "https://render.worldofwarcraft.com/us/icons/56/$($imagesMetiers[$idMetier]).jpg"
        $origine = 'image classique'
    }
    if ($nom) { $icones[$cle] = $nom; Write-Host "Icone du metier $idMetier : $nom ($origine)" }
    else { Write-Host "Icone du metier $idMetier introuvable." -ForegroundColor Yellow }
    return $nom
}

# Numero de l'objet fabrique, pour les liens Wowhead. Ne change jamais : garde pour de bon.
# 0 = la recette ne fabrique pas d'objet (enchantements).
$fichierObjets = Join-Path $dossier 'objets.json'
$objets = @{}
if (Test-Path $fichierObjets) {
    ([IO.File]::ReadAllText($fichierObjets, $utf8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $objets[$_.Name] = $_.Value }
}
function Save-Objets { Save-Table $objets $fichierObjets }
function Get-IdObjet($idMetier, $idRecette) {
    if ($null -ne $objets[$idRecette]) { return [int]$objets[$idRecette] }
    $espace = "static-forever-$Region"
    if ("$($metiersVus[$idMetier].key.href)" -match 'namespace=([^&]+)') { $espace = $Matches[1] }
    try { $recette = Get-Recette $idRecette $espace } catch { return 0 }
    if (-not $recette) { return 0 }
    $objets[$idRecette] = [int]$recette.crafted_item.id
    return $objets[$idRecette]
}

function Test-LieRamasse($idMetier, $idRecette) {
    # $true = lie quand ramasse, $false = echangeable, $null = Blizzard ne le dit pas
    $etat = (Get-Fiche $idMetier $idRecette).Substring(0, 1)
    if ($etat -eq '?') { return $null }
    return ($etat -eq '1')
}

# Emplacements des enchantements, dans l'ordre d'affichage. Le nom anglais de la
# recette suit toujours le modele "Enchant <emplacement> - <effet>".
$emplacements = [ordered]@{
    'Weapon'    = 'Armes'
    '2H Weapon' = "Armes $([char]0xE0) deux mains"
    'Off-Hand'  = 'Main gauche'
    'Shield'    = 'Boucliers'
    'Necklace'  = 'Colliers'
    'Cloak'     = 'Capes'
    'Chest'     = 'Plastrons'
    'Bracer'    = 'Brassards'
    'Gloves'    = 'Gants'
    'Boots'     = 'Bottes'
}
$autres = 'Huiles et autres'

function Get-Emplacement($l) {
    # Renvoie l'emplacement et un nom court : "Ench. de bottes (Esprit)" -> Bottes, "Esprit"
    if ($l.IdMetier -ne '333') { return @{ Section = ''; Nom = $l.Recette } }
    if ($l.'Nom anglais' -notmatch '^Enchant (.+?) - (.+)$') { return @{ Section = $autres; Nom = $l.Recette } }
    $section = $emplacements[$Matches[1]]
    if (-not $section) { return @{ Section = $autres; Nom = $l.Recette } }
    $effet = $Matches[2]                                      # nom anglais si pas de traduction
    if ($l.Recette -cne $l.'Nom anglais') {
        if ($l.Recette -match '\((.+)\)\s*$') { $effet = $Matches[1] }
        elseif ($l.Recette -match "\s[-$([char]0x2013)]\s(.+)$") { $effet = $Matches[1] }
        else { $effet = $l.Recette }
    }
    return @{ Section = $section; Nom = $effet.Substring(0, 1).ToUpper() + $effet.Substring(1) }
}

$selection = New-Object Collections.Generic.List[object]
$dejaVu = @{}
$personne = @(); $lies = @(); $nonVerifies = @()
function Read-Liste($chemin) {
    # Une recette par ligne ; ce qui suit un # est un commentaire
    return @(Get-Content $chemin -Encoding UTF8 | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ })
}
function Find-Recette($entree) {
    # Une ligne est "ID ; nom", ou bien juste un nom (francais ou anglais).
    # Renvoie l'ID, ou $null si personne ne connait cette recette.
    if ($entree -match '^(\d+)\s*(;|$)') { if ($parRecette.ContainsKey($Matches[1])) { return $Matches[1] } else { return $null } }
    $cle = Get-Cle $entree
    if ($index[$cle]) { return $index[$cle] }
    return $index[($cle -replace ' kit$', '')]   # l'objet "Basic Campfire Kit" vient de la recette "Basic Campfire"
}
$entrees = @(Read-Liste $fichierListe)
$n = 0
foreach ($entree in $entrees) {
    $n++
    Write-Progress -Activity 'Verification des crafts utiles' -Status $entree -PercentComplete (100 * $n / $entrees.Count)
    $idRecette = Find-Recette $entree
    if (-not $idRecette) { $personne += ($entree -replace '^\d+\s*;\s*', ''); continue }
    if ($dejaVu[$idRecette]) { continue }
    $dejaVu[$idRecette] = $true

    $l = $parRecette[$idRecette][0]
    if ($l.IdMetier -ne '333' -or $l.'Nom anglais' -notlike 'Enchant *') {   # un enchantement ne cree pas d'objet
        $lie = Test-LieRamasse $l.IdMetier $idRecette
        if ($lie) { $lies += $l.Recette; continue }
        if ($null -eq $lie) { $nonVerifies += $l.Recette }
    }
    $place = Get-Emplacement $l
    $selection.Add([pscustomobject]@{
        Id       = $idRecette
        IdMetier = $l.IdMetier
        Metier   = $l.Metier
        Section  = $place.Section
        Recette  = $place.Nom
        Persos   = @($parRecette[$idRecette] | ForEach-Object { $_.Personnage } | Sort-Object -Unique)
    })
}
Write-Progress -Activity 'Verification des crafts utiles' -Completed
Save-Fiches

Write-Host "`n$($selection.Count) crafts a afficher."
if ($lies) { Write-Host "Retires car lies quand ramasses ($($lies.Count)) : $($lies -join ', ')" -ForegroundColor Yellow }
if ($nonVerifies) { Write-Host "Liaison non verifiee, gardes ($($nonVerifies.Count)) : $($nonVerifies -join ', ')" -ForegroundColor Yellow }
if ($personne) { Write-Host "Connus de personne pour l'instant ($($personne.Count)) : $($personne -join ', ')" }

# --- 6 ter. Recettes manquantes : presentes en jeu, mais connues de personne ---
function Get-CleNom($texte) { return ((Get-Cle $texte) -replace '[^a-z0-9]+', ' ').Trim() }   # "Off Hand" = "Off-Hand"
function Get-Camp {
    # HORDE ou ALLIANCE, d'apres la fiche de la guilde ; '' si Blizzard ne le dit pas
    $camp = "$($roster.guild.faction.type)"
    if (-not $camp) { try { $camp = "$((Get-Api "/data/wow/guild/$([Uri]::EscapeDataString($slug))").faction.type)" } catch { } }
    return $camp.ToUpperInvariant()
}
function Find-Manquantes {
    # recettes_disponibles.txt dit ce qui existe vraiment en jeu : le catalogue de Blizzard,
    # lui, contient aussi des recettes d'autres versions ou de raids pas encore ouverts.
    $fichierDispo = Join-Path $PSScriptRoot 'recettes_disponibles.txt'
    if (-not (Test-Path $fichierDispo)) { Write-Host 'recettes_disponibles.txt absent : pas de recettes manquantes.' -ForegroundColor Yellow; return }
    $camp = Get-Camp
    Write-Host "Camp de la guilde : $(if ($camp) { $camp } else { 'inconnu, aucun tri par camp' })"
    $dispo = @{}
    $idMetier = ''
    $autreCamp = 0
    foreach ($ligne in (Read-Liste $fichierDispo)) {
        if ($ligne -match '^\[(\d+)\]$') { $idMetier = $Matches[1]; $dispo[$idMetier] = New-Object Collections.Generic.List[object]; continue }
        $c = @($ligne -split '\s*;\s*')
        if (-not $idMetier -or $c.Count -lt 2 -or $c[0] -notmatch '^\d+$') { Write-Host "Ligne ignoree dans recettes_disponibles.txt : $ligne" -ForegroundColor Yellow; continue }
        $dispo[$idMetier].Add([pscustomobject]@{ Objet = [int]$c[0]; Nom = $c[1]; Cle = Get-CleNom $c[1]; Niveau = [int]"0$($c[2])"; Source = "$($c[3])"; Camp = "$($c[4])".ToUpperInvariant(); Vu = $false })
    }

    $introuvables = @(); $exclues = 0
    foreach ($idMetier in @($dispo.Keys | Where-Object { $metiersVus[$_] })) {
        $espace = "static-forever-$Region"
        if ("$($metiersVus[$idMetier].key.href)" -match 'namespace=([^&]+)') { $espace = $Matches[1] }
        # Tout le catalogue du metier, avec les noms anglais
        $catalogue = @{}
        try {
            foreach ($palier in (Get-Api "/data/wow/profession/$idMetier" $espace 'en_US').skill_tiers) {
                foreach ($categorie in (Get-Api "/data/wow/profession/$idMetier/skill-tier/$($palier.id)" $espace 'en_US').categories) {
                    foreach ($recette in $categorie.recipes) { $catalogue[[string]$recette.id] = "$($recette.name)" }
                }
            }
        }
        catch { Write-Host "Catalogue illisible : metier $idMetier (code $(Get-CodeHttp $_))" -ForegroundColor Yellow; continue }

        # Les recettes connues prennent leur ligne d'abord, puis les autres. Meme objet et meme
        # nom, sinon meme objet s'il n'y a qu'une ligne pour lui, sinon meme nom sans objet.
        $parObjet = $dispo[$idMetier] | Where-Object { $_.Objet } | Group-Object Objet -AsHashTable -AsString
        if (-not $parObjet) { $parObjet = @{} }
        $parNom = $dispo[$idMetier] | Group-Object Cle -AsHashTable -AsString
        $ids = @($catalogue.Keys | Where-Object { $rangs -notcontains $catalogue[$_] } | Sort-Object { -not $parRecette.ContainsKey($_) }, { -[int]$_ })
        $connues = @($parRecette.Keys | Where-Object { $parRecette[$_][0].IdMetier -eq $idMetier -and -not $catalogue.ContainsKey($_) })
        foreach ($passe in 1, 2, 3) {
            foreach ($idRecette in $connues + $ids) {
                if (-not $idRecette -or $trouvees[$idRecette]) { continue }
                $connue = $parRecette.ContainsKey($idRecette)
                $nomAnglais = if ($connue) { $parRecette[$idRecette][0].'Nom anglais' } else { $catalogue[$idRecette] }
                $cle = Get-CleNom $nomAnglais
                $objet = Get-IdObjet $idMetier $idRecette
                $memeObjet = @(if ($objet) { $parObjet[[string]$objet] })
                $lignesDispo = switch ($passe) {
                    1 { @($memeObjet | Where-Object { $_.Cle -eq $cle }) }
                    2 { if ($memeObjet.Count -eq 1) { $memeObjet } }
                    3 { @($parNom[$cle] | Where-Object { $_ -and (-not $_.Objet -or -not $objet) }) }
                }
                $d = @($lignesDispo | Where-Object { $_ -and -not $_.Vu })[0]
                if (-not $d) { continue }
                $d.Vu = $true
                $trouvees[$idRecette] = $true
                if ($connue) { $niveauxRequis[$idRecette] = $d.Niveau; $sources[$idRecette] = $d.Source; continue }
                if ($d.Camp -and $camp -and $d.Camp -ne $camp) { $autreCamp++; continue }
                $traduit = $nomsRecettes[$idRecette]
                [pscustomobject]@{
                    Id = $idRecette; IdMetier = $idMetier; Niveau = $d.Niveau; Source = $d.Source
                    'Nom anglais' = $nomAnglais; Recette = $(if ($traduit) { $traduit } else { $nomAnglais })
                }
            }
        }
        $exclues += @($ids | Where-Object { -not $trouvees[$_] -and -not $parRecette.ContainsKey($_) }).Count
        $introuvables += @($dispo[$idMetier] | Where-Object { -not $_.Vu } | ForEach-Object { $_.Nom })
        Save-Objets
    }
    Write-Host "Recettes du catalogue laissees de cote (absentes de recettes_disponibles.txt) : $exclues"
    if ($autreCamp) { Write-Host "Impossibles pour ce camp : $autreCamp" }
    if ($introuvables) { Write-Host "Pas dans le catalogue de Blizzard ($($introuvables.Count)) : $($introuvables -join ', ')" -ForegroundColor Yellow }
}
# --- 6 quater. Dernieres trouvailles : recettes apprises depuis la mise a jour precedente ---
# connues.json garde ce que chaque membre connaissait ; trouvailles.json, les nouveautes.
$joursAffiches = 30        # au-dela, une trouvaille n'est plus montree
$niveauTrouvaille = 250    # en dessous, seuls les Pepites sont montres
function Test-Maitre($idRecette) { return "$($sources[$idRecette])" -match '^(Ma.tre|Apprise)' }
function Update-Trouvailles {
    $fichierConnues = Join-Path $dossier 'connues.json'
    $fichierTrouvailles = Join-Path $dossier 'trouvailles.json'
    $connues = @{}; $dejaVues = @{}; $liste = @(); $notees = @{}
    if (Test-Path $fichierConnues) {
        ([IO.File]::ReadAllText($fichierConnues, $utf8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object {
            $connues[$_.Name] = @{}
            foreach ($id in ("$($_.Value)" -split ',')) { if ($id) { $connues[$_.Name][$id] = $true; $dejaVues[$id] = $true } }
        }
    }
    $limite = [int](Get-Date).AddDays(-2 * $joursAffiches).ToString('yyyyMMdd')
    if (Test-Path $fichierTrouvailles) {
        $anciennes = [IO.File]::ReadAllText($fichierTrouvailles, $utf8) | ConvertFrom-Json
        # Les premieres de la guilde sont gardees sans limite, pour le message Discord
        foreach ($t in $anciennes) { if ($t -and ([int]$t.jour -ge $limite -or $t.premiere)) { $liste += $t; $notees["$($t.perso)|$($t.recette)"] = $true } }
    }
    $jour = [int](Get-Date).ToString('yyyyMMdd')
    foreach ($groupe in ($lignes | Group-Object Personnage | Sort-Object Name)) {
        $perso = $groupe.Name
        $ids = @($groupe.Group | ForEach-Object { [string]$_.'ID recette' } | Sort-Object -Unique)
        if ($connues.ContainsKey($perso)) {
            $nouvelles = @($ids | Where-Object { -not $connues[$perso][$_] -and -not $notees["$perso|$_"] -and -not (Test-Maitre $_) -and ($sources[$_] -or $utiles[$_]) })
            # Beaucoup d'un coup : un profil ou un metier qui redevient visible, pas des trouvailles
            if ($nouvelles.Count -le 25) {
                foreach ($id in $nouvelles) {
                    $liste += [pscustomobject]@{ jour = $jour; perso = $perso; recette = [int]$id; premiere = [int](-not $dejaVues[$id]) }
                }
            }
        }
        else { $connues[$perso] = @{} }   # nouveau membre : ce qu'il connait deja ne compte pas
        foreach ($id in $ids) { $connues[$perso][$id] = $true }
    }
    # Rien n'est jamais retire de connues.json : un metier oublie puis repris ne compte pas deux fois
    $table = @{}
    foreach ($perso in $connues.Keys) { $table[$perso] = @($connues[$perso].Keys | Sort-Object { [int]$_ }) -join ',' }
    Save-Table $table $fichierConnues
    $textes = foreach ($t in $liste) { "{`"jour`":$($t.jour),`"perso`":$(Get-Json $t.perso),`"recette`":$($t.recette),`"premiere`":$($t.premiere)}" }
    [IO.File]::WriteAllText($fichierTrouvailles, "[`n$(@($textes) -join ",`n")`n]", $utf8)

    # Pour Discord : les 10 dernieres Pepites que personne ne connaissait dans la guilde
    $script:decouvertes = @($liste | Where-Object { $_.premiere -and $utiles[[string]$_.recette] -and $numPerso.ContainsKey($_.perso) -and $parRecette.ContainsKey([string]$_.recette) } |
            Group-Object { "$($_.jour)|$($_.recette)" } | ForEach-Object {
                [pscustomobject]@{ Jour = [int]$_.Group[0].jour; Recette = $parRecette[[string]$_.Group[0].recette][0].Recette; Metier = [string]$parRecette[[string]$_.Group[0].recette][0].IdMetier; Persos = @($_.Group | ForEach-Object { $_.perso } | Sort-Object -Unique) }
            } | Sort-Object { -$_.Jour }, Recette | Select-Object -First 10)

    # Pour le site : les Pepites et les recettes de haut niveau, les plus recentes d'abord
    $debut = [int](Get-Date).AddDays(-$joursAffiches).ToString('yyyyMMdd')
    return @($liste | Where-Object {
            $id = [string]$_.recette
            $_.jour -ge $debut -and $numPerso.ContainsKey($_.perso) -and $parRecette.ContainsKey($id) -and -not (Test-Maitre $id) -and
            ($utiles[$id] -or ($sources[$id] -and $niveauxRequis[$id] -ge $niveauTrouvaille))
        } | Sort-Object { -$_.jour }, perso, recette)
}
$decouvertes = @()
$sources = @{}         # ou s'apprennent les recettes connues, d'apres recettes_disponibles.txt
$trouvees = @{}
$niveauxRequis = @{}   # niveau demande par les recettes connues, pour le tri du site

# --- 6 bis. Mini-site : remplace le bloc de donnees dans crafts_guilde.html ---
if ($Site) {
    $fichierSite = Join-Path $PSScriptRoot 'crafts_guilde.html'
    if (-not (Test-Path $fichierSite)) {
        Write-Host "Fichier introuvable : $fichierSite" -ForegroundColor Red
        exit 1
    }
    $utiles = @{}
    foreach ($c in $selection) { $utiles[$c.Id] = $true }
    # Les choix faits en mode admin sur le site passent avant crafts_utiles.txt
    $choixAdmin = @{}
    if ($env:COMPTEUR) {
        try {
            $reponse = Invoke-RestMethod -Uri "$($env:COMPTEUR.TrimEnd('/'))/pepites" -TimeoutSec 20
            if ($reponse -is [string]) { throw 'ancienne version du compteur' }
            $reponse.PSObject.Properties | Where-Object { $_.Name -match '^\d+$' } | ForEach-Object { $choixAdmin[$_.Name] = [int]$_.Value }
            Write-Host "Pepites changees en mode admin : $($choixAdmin.Count)"
        }
        catch { Write-Host "Pepites du mode admin non lues ($($_.Exception.Message)) : crafts_utiles.txt sert seul." }
    }
    foreach ($id in $choixAdmin.Keys) { if ($choixAdmin[$id]) { $utiles[$id] = $true } else { $utiles.Remove($id) } }
    $idMetiers = @($lignes | Group-Object IdMetier | Sort-Object { $_.Group[0].Metier } | ForEach-Object { $_.Name })
    $nomsPersos = @($lignes | ForEach-Object { $_.Personnage } | Sort-Object -Unique)
    $numMetier = @{}; for ($i = 0; $i -lt $idMetiers.Count; $i++) { $numMetier[$idMetiers[$i]] = $i }
    $numPerso = @{}; for ($i = 0; $i -lt $nomsPersos.Count; $i++) { $numPerso[$nomsPersos[$i]] = $i }

    $niveaux = @{}
    foreach ($l in $lignes) {
        if (-not $niveaux[$l.Personnage]) { $niveaux[$l.Personnage] = @{} }
        $niveaux[$l.Personnage][[string]$numMetier[$l.IdMetier]] = [int]$l.Niveau
    }
    Write-Host "Classes connues : $(@($nomsPersos | Where-Object { $classes[$_] }).Count) sur $($nomsPersos.Count), niveaux connus : $(@($nomsPersos | Where-Object { $niveauxPersos[$_] }).Count)."
    $jsonPersos = foreach ($p in $nomsPersos) {
        $m = foreach ($cle in ($niveaux[$p].Keys | Sort-Object { -$niveaux[$p][$_] })) { "`"$cle`":$($niveaux[$p][$cle])" }
        "[$(Get-Json $p),{$(@($m) -join ',')},$([int]$classes[$p]),$([int]$niveauxPersos[$p])]"
    }

    $n = 0
    $jsonFiches = New-Object Collections.Generic.List[string]
    $jsonIcones = New-Object Collections.Generic.List[string]
    $images = @{}
    $sansIcone = 0
    $jsonObjets = New-Object Collections.Generic.List[string]
    New-Item -ItemType Directory -Force $dossierIcones | Out-Null
    function Add-Craft($l, $idRecette) {
        # Icone, infobulle et lien d'une recette. Renvoie l'icone et : 1 = objet lie quand ramasse, 0 = non, null = inconnu
        $fiche = Get-Fiche $l.IdMetier $idRecette
        $icone = Get-Icone $l.IdMetier $idRecette
        if ($icone) { $jsonIcones.Add("`"${idRecette}`":`"$icone`"") }
        if ($l.'Nom anglais' -notlike 'Enchant *') {
            $idObjet = Get-IdObjet $l.IdMetier $idRecette
            if ($idObjet) { $jsonObjets.Add("`"${idRecette}`":$idObjet") }
        }
        if ($fiche.Length -gt 1) { $jsonFiches.Add("`"${idRecette}`":" + $fiche.Substring(1)) }
        $lieJson = $fiche.Substring(0, 1)
        if ($l.'Nom anglais' -like 'Enchant *') { $lieJson = '0' }   # un enchantement ne cree pas d'objet
        elseif ($lieJson -eq '?') { $lieJson = 'null' }
        return @{ Icone = $icone; Lie = $lieJson }
    }
    $jsonCrafts = foreach ($idRecette in @($parRecette.Keys | Sort-Object { [int]$_ })) {
        $n++
        $l = $parRecette[$idRecette][0]
        if ($rangs -contains $l.'Nom anglais') { continue }
        Write-Progress -Activity 'Mini-site : lecture des objets et des icones (long la premiere fois)' -Status "$n/$($parRecette.Count)" -PercentComplete (100 * $n / $parRecette.Count)
        $craft = Add-Craft $l $idRecette
        if ($craft.Icone) { $images[$craft.Icone] = $true } else { $sansIcone++ }
        $lieJson = $craft.Lie
        if ($n % 100 -eq 0) { Save-Fiches; Save-Icones; Save-Objets }
        $quiJson = @($parRecette[$idRecette] | ForEach-Object { $numPerso[$_.Personnage] } | Sort-Object -Unique) -join ','
        "[$idRecette,$($numMetier[$l.IdMetier]),$(Get-Json $l.Recette),$(Get-Json $l.'Nom anglais'),$(Get-Json (Get-Emplacement $l).Section),$([int][bool]$utiles[$idRecette]),$lieJson,[$quiJson]]"
    }
    Write-Progress -Activity 'Mini-site : lecture des objets et des icones (long la premiere fois)' -Completed

    # Recettes presentes en jeu que personne ne connait (bouton "Recettes manquantes")
    $manquantes = @(Find-Manquantes)
    $indexManque = @{}
    foreach ($m in $manquantes) {
        foreach ($cle in $m.Id, (Get-Cle $m.Recette), (Get-Cle $m.'Nom anglais')) { if (-not $indexManque[$cle]) { $indexManque[$cle] = $m.Id } }
    }
    function Find-Manque($entree) {
        # Comme Find-Recette, mais parmi les recettes manquantes
        if ($entree -match '^(\d+)\s*(;|$)') { return $indexManque[$Matches[1]] }
        $cle = Get-Cle $entree
        if ($indexManque[$cle]) { return $indexManque[$cle] }
        return $indexManque[($cle -replace ' kit$', '')]
    }
    $utilesManque = @{}
    foreach ($entree in $entrees) { $idRecette = Find-Manque $entree; if ($idRecette) { $utilesManque[$idRecette] = $true } }
    foreach ($id in $choixAdmin.Keys) { if ($choixAdmin[$id]) { $utilesManque[$id] = $true } else { $utilesManque.Remove($id) } }
    $n = 0
    $jsonManquants = foreach ($m in $manquantes) {
        $n++
        Write-Progress -Activity 'Mini-site : recettes manquantes (long la premiere fois)' -Status "$n/$($manquantes.Count)" -PercentComplete (100 * $n / $manquantes.Count)
        $craft = Add-Craft $m $m.Id
        if (-not $craft.Icone) { $sansIcone++ }
        if ($n % 100 -eq 0) { Save-Fiches; Save-Icones; Save-Objets; Write-Host "  recettes manquantes : $n/$($manquantes.Count)" }
        "[$($m.Id),$($numMetier[$m.IdMetier]),$(Get-Json $m.Recette),$(Get-Json $m.'Nom anglais'),$(Get-Json (Get-Emplacement $m).Section),$([int][bool]$utilesManque[$m.Id]),$($craft.Lie),$([int]$m.Niveau),$(Get-Json $m.Source)]"
    }
    Write-Progress -Activity 'Mini-site : recettes manquantes (long la premiere fois)' -Completed
    $jsonIconesMetiers = foreach ($idMetier in $idMetiers) {
        $icone = Get-IconeMetier $idMetier
        if ($icone) { $images[$icone] = $true }
        "`"$icone`""
    }
    Save-Fiches
    Save-Icones
    Save-Objets
    # Les images sont ecrites en texte (base64) dans la page : elle reste un seul fichier
    $jsonImages = foreach ($nom in ($images.Keys | Sort-Object)) {
        "`"$nom`":`"$([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $dossierIcones "$nom.jpg"))))`""
    }

    $jsonMetiers = foreach ($idMetier in $idMetiers) { Get-Json (@($lignes | Where-Object { $_.IdMetier -eq $idMetier })[0].Metier) }
    # Filtre "Campement" du site : les objets de crafts_campement.txt, dans l'ordre du fichier
    $campement = @()
    $fichierCamp = Join-Path $PSScriptRoot 'crafts_campement.txt'
    if (Test-Path $fichierCamp) {
        foreach ($entree in (Read-Liste $fichierCamp)) {
            $idRecette = Find-Recette $entree
            if (-not $idRecette) { $idRecette = Find-Manque $entree }
            if ($idRecette -and $campement -notcontains $idRecette) { $campement += $idRecette }
        }
        Write-Host "Campement : $($campement.Count) objets."
    }
    # Bouton "Conso Raid" du site : consos_raid.txt, un bloc [role] suivi de ses recettes
    $roles = [ordered]@{}
    $fichierConsos = Join-Path $PSScriptRoot 'consos_raid.txt'
    if (Test-Path $fichierConsos) {
        $role = ''
        $consosAbsentes = @()
        foreach ($entree in (Read-Liste $fichierConsos)) {
            if ($entree -match '^\[(.+)\]$') { $role = $Matches[1].Trim(); if (-not $roles.Contains($role)) { $roles[$role] = @() }; continue }
            if (-not $role) { continue }
            $idRecette = Find-Recette $entree
            if (-not $idRecette) { $idRecette = Find-Manque $entree }
            if (-not $idRecette) { $consosAbsentes += ($entree -replace '^\d+\s*;\s*', ''); continue }
            if ($roles[$role] -notcontains $idRecette) { $roles[$role] += $idRecette }
        }
        Write-Host "Conso Raid : $(@($roles.Values | ForEach-Object { $_ } | Sort-Object -Unique).Count) recettes, $($roles.Count) roles."
        if ($consosAbsentes) { Write-Host "Conso Raid introuvables : $(@($consosAbsentes | Sort-Object -Unique) -join ', ')" -ForegroundColor Yellow }
    }
    $jsonConsos = foreach ($role in $roles.Keys) { if ($roles[$role]) { "[$(Get-Json $role),[$($roles[$role] -join ',')]]" } }
    # Sons de la crotte : tous les fichiers prout*.mp3 places a cote du script
    $jsonSons = foreach ($son in (Get-ChildItem $PSScriptRoot -Filter 'prout*.mp3' -File | Sort-Object Name)) {
        if ($son.Length -gt 300KB) { Write-Host "$($son.Name) ignore : plus de 300 Ko." -ForegroundColor Yellow; continue }
        Write-Host "Son ajoute : $($son.Name)"
        "`"$([Convert]::ToBase64String([IO.File]::ReadAllBytes($son.FullName)))`""
    }
    $trouvailles = @(Update-Trouvailles)
    $jsonTrouvailles = foreach ($t in $trouvailles) { "[$($t.jour),$($numPerso[$t.perso]),$($t.recette),$($t.premiere)]" }
    Write-Host "Dernieres trouvailles : $($trouvailles.Count) recette(s) sur $joursAffiches jours."
    $jsonRequis = foreach ($cle in $niveauxRequis.Keys) { "`"${cle}`":$($niveauxRequis[$cle])" }
    $quand = (Get-Date).ToString('dd/MM/yyyy HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    $json = "{`"maj`":`"$quand`",`"guilde`":$(Get-Json $Guilde),`"prives`":$($inaccessibles.Count),`n`"metiers`":[$(@($jsonMetiers) -join ',')],`n`"iconesMetiers`":[$(@($jsonIconesMetiers) -join ',')],`n`"campement`":[$($campement -join ',')],`n`"consos`":[$(@($jsonConsos) -join ',')],`n`"sons`":[$(@($jsonSons) -join ',')],`n`"persos`":[`n$(@($jsonPersos) -join ",`n")],`n`"crafts`":[`n$(@($jsonCrafts) -join ",`n")],`n`"manquants`":[`n$(@($jsonManquants) -join ",`n")],`n`"trouvailles`":[$(@($jsonTrouvailles) -join ',')],`n`"requis`":{$($jsonRequis -join ',')},`n`"fiches`":{`n$($jsonFiches -join ",`n")},`n`"objets`":{$($jsonObjets -join ',')},`n`"icones`":{$($jsonIcones -join ',')},`n`"images`":{`n$(@($jsonImages) -join ",`n")}}"

    $html = [IO.File]::ReadAllText($fichierSite, $utf8)
    $balise = '<script type="application/json" id="donnees">'
    $debut = $html.IndexOf($balise)
    $fin = if ($debut -ge 0) { $html.IndexOf('</script>', $debut) } else { -1 }
    if ($fin -lt 0) {
        Write-Host 'crafts_guilde.html est abime : retelecharge-le.' -ForegroundColor Red
        exit 1
    }
    [IO.File]::WriteAllText($fichierSite, $html.Substring(0, $debut + $balise.Length) + $json + $html.Substring($fin), $utf8)
    Write-Host "Mini-site mis a jour : $(@($jsonCrafts).Count) crafts, $($manquantes.Count) recettes manquantes, $($jsonFiches.Count) infobulles, $($jsonIcones.Count) icones, $($jsonObjets.Count) liens d'objets" -ForegroundColor Green
    Write-Host "  -> $fichierSite"
    if ($sansIcone) { Write-Host "$sansIcone crafts sans icone chez Blizzard." -ForegroundColor Yellow }
}
if (-not ($Apercu -or $Discord)) { exit 0 }

# --- 7. Mise en page : un message par metier (ou plusieurs si c'est trop long) ---
$icones = @{ '171' = 0x1F9EA; '164' = 0x1F528; '333' = 0x2728; '202' = 0x1F527; '165' = 0x1F9E4
             '197' = 0x1F9F5; '186' = 0x26CF; '185' = 0x1F372; '129' = 0x1FA79; '356' = 0x1F3A3 }
$couleurs = @{ '171' = 0x2ECC71; '164' = 0x95A5A6; '333' = 0x9B59B6; '202' = 0xE67E22; '165' = 0xA0522D
               '197' = 0x3498DB; '186' = 0x7F8C8D; '185' = 0xF1C40F; '129' = 0xE74C3C; '356' = 0x1ABC9C }
$maxPersos = 12      # au-dela : "+ 3 autres"
# Discord refuse plus de 2000 caracteres par message, et 4096 par encadre
$maxTexte = if ($Encadre) { 3900 } else { 1850 }

$messages = New-Object Collections.Generic.List[object]
foreach ($groupe in ($selection | Group-Object IdMetier | Sort-Object { $_.Group[0].Metier })) {
    $blocs = New-Object Collections.Generic.List[string]
    $texte = ''
    $sectionEnCours = ''
    # Les sections vides d'abord (autres metiers), puis les emplacements dans l'ordre
    $crafts = foreach ($section in @('') + @($emplacements.Values) + $autres) { $groupe.Group | Where-Object { $_.Section -eq $section } }
    foreach ($c in $crafts) {
        $noms = @($c.Persos | Select-Object -First $maxPersos) -join ', '
        if ($c.Persos.Count -gt $maxPersos) { $noms += " + $($c.Persos.Count - $maxPersos) autres" }
        $ligne = "**$($c.Recette)** : $noms`n"
        $entete = if ($c.Section) { "### $($c.Section)`n" } else { '' }
        if ($c.Section -ne $sectionEnCours) { $ajout = $entete + $ligne } else { $ajout = $ligne }
        if ($texte.Length + $ajout.Length -gt $maxTexte) { $blocs.Add($texte); $texte = ''; $ajout = $entete + $ligne }
        $texte += $ajout
        $sectionEnCours = $c.Section
    }
    $blocs.Add($texte)
    for ($i = 0; $i -lt $blocs.Count; $i++) {
        $icone = if ($icones[$groupe.Name]) { [char]::ConvertFromUtf32($icones[$groupe.Name]) + ' ' } else { '' }
        $titre = $icone + $groupe.Group[0].Metier
        if ($blocs.Count -gt 1) { $titre += " ($($i + 1)/$($blocs.Count))" }
        $messages.Add([pscustomobject]@{
            Cle = "$($groupe.Name)-$i"; Titre = $titre; Texte = $blocs[$i].TrimEnd(); Couleur = [int]$couleurs[$groupe.Name]
        })
    }
}

# Le site et les decouvertes. Avec DISCORD_LISTE = non, c'est le seul message du salon ;
# sinon il vient apres la liste, donc c'est le premier qu'on voit en ouvrant le salon.
$fichierTexte = Join-Path $PSScriptRoot 'message_discord.txt'      # {lien}, {decouvertes} et {date} y sont remplaces
if ($env:ADRESSE_SITE -and $messages.Count -and (Test-Path $fichierTexte)) {
    $francais = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
    $lignesTexte = foreach ($d in $decouvertes) {
        $jour = [datetime]::ParseExact("$($d.Jour)", 'yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture)
        $quand = $jour.ToString($(if ($jour.Year -eq (Get-Date).Year) { 'd MMMM' } else { 'd MMMM yyyy' }), $francais)
        $emoji = if ($icones[$d.Metier]) { [char]::ConvertFromUtf32($icones[$d.Metier]) } else { [char]::ConvertFromUtf32(0x2728) }
        $qui = @($d.Persos | ForEach-Object { "**$_**" })
        if ($qui.Count -gt 1) { $qui = ($qui[0..($qui.Count - 2)] -join ', ') + " et $($qui[-1])" }
        "$emoji **$($d.Recette)**, gr$([char]0xE2)ce $([char]0xE0) $qui ($quand)"
    }
    if (-not $lignesTexte) { $lignesTexte = "Rien de nouveau pour l'instant." }
    $texte = [IO.File]::ReadAllText($fichierTexte, $utf8).Replace("`r", '').Trim()
    $maintenant = Get-Date
    $texte = $texte.Replace('{lien}', "<$env:ADRESSE_SITE>").Replace('{date}', "$($maintenant.ToString('d MMMM', $francais)) $([char]0xE0) $($maintenant.Hour) h $($maintenant.ToString('mm'))")   # < > : pas de grand apercu sous le lien
    $lignesTexte = @($lignesTexte)
    while ($lignesTexte.Count -gt 1 -and ($texte.Length + ($lignesTexte -join "`n> ").Length) -gt 1990) { $lignesTexte = @($lignesTexte | Select-Object -SkipLast 1) }   # Discord refuse plus de 2000 caracteres
    $texte = $texte.Replace('> {decouvertes}', '> ' + ($lignesTexte -join "`n> ")).Replace('{decouvertes}', ($lignesTexte -join "`n"))   # > : barre verticale devant chaque ligne
    if ($env:DISCORD_LISTE -eq 'non') { $messages.Clear() }      # les anciens messages de liste sont supprimes plus bas
    $messages.Add([pscustomobject]@{ Cle = 'site'; Titre = ''; Texte = $texte; Couleur = 0xC5331E })
}

if ($Apercu) {
    foreach ($m in $messages) { Write-Host "`n=== $($m.Titre) ===" -ForegroundColor Cyan; Write-Host ($m.Texte.Replace('**', '') -replace '(?m)^### (.+)$', "`n[ `$1 ]") }
    Write-Host "`nApercu seulement : rien n'a ete envoye." -ForegroundColor Green
    exit 0
}
if (-not $messages.Count) {
    # Securite : une panne ne doit pas vider le salon
    Write-Host 'Rien a publier, Discord n''est pas modifie.' -ForegroundColor Red
    exit 1
}

# --- 8. Publication sur Discord ---
$webhook = "$env:DISCORD_WEBHOOK".Trim()
if (-not $webhook -and (Test-Path $fichierWebhook)) {
    $webhook = (Import-Clixml $fichierWebhook).GetNetworkCredential().Password
}
if (-not $webhook) {
    $saisie = Read-Host 'Adresse du webhook Discord' -AsSecureString
    $c = New-Object Management.Automation.PSCredential('webhook', $saisie)
    $webhook = $c.GetNetworkCredential().Password.Trim()
    if ($webhook -notmatch '^https://(canary\.|ptb\.)?discord(app)?\.com/api/webhooks/\d+/[\w-]+$') {
        Write-Host 'Adresse invalide : elle commence par https://discord.com/api/webhooks/' -ForegroundColor Red
        exit 1
    }
    $propre = ConvertTo-SecureString $webhook -AsPlainText -Force
    New-Object Management.Automation.PSCredential('webhook', $propre) | Export-Clixml $fichierWebhook
}

function Send-Discord($methode, $url, $contenu) {
    # Renvoie la reponse, ou $null si le message ou le webhook n'existe plus (404)
    for ($essai = 0; ; $essai++) {
        try {
            $web = New-Object Net.WebClient
            $web.Headers['Content-Type'] = 'application/json'
            $web.Headers['User-Agent'] = 'RecettesGuilde/1.0'
            $web.Encoding = [Text.Encoding]::UTF8
            $corps = if ($contenu) { $contenu | ConvertTo-Json -Depth 6 } else { '' }
            $reponse = $web.UploadString($url, $methode, $corps)
            if ($reponse) { return $reponse | ConvertFrom-Json }
            return $true
        }
        catch {
            $code = Get-CodeHttp $_
            if ($code -eq 404) { return $null }
            # Connexion coupee (code 0) : on reessaie, sauf un POST, qui pourrait etre deja passe
            $coupure = $code -eq 0 -and $methode -ne 'POST'
            if (($code -eq 429 -or $code -ge 500 -or $coupure) -and $essai -lt 4) { Start-Sleep -Seconds (2 + 2 * $essai); continue }
            throw "Discord a refuse l'envoi (code $code)."
        }
    }
}

# Identifiants des messages deja publies, pour les modifier au lieu d'en reposter
$anciens = @{}
if (Test-Path $fichierMessages) {
    (Get-Content $fichierMessages -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $anciens[$_.Name] = $_.Value }
}
$date = "Mis $([char]0xE0) jour le $((Get-Date).ToString('dd/MM/yyyy HH:mm', [Globalization.CultureInfo]::InvariantCulture))"
# Discord ajoute toujours un nouveau message en bas. S'il en faut un de plus,
# on republie tout pour garder les metiers dans l'ordre, sauf s'il va a la fin.
$premierNouveau = -1; $dernierAncien = -1
for ($i = 0; $i -lt $messages.Count; $i++) {
    if ($anciens[$messages[$i].Cle]) { $dernierAncien = $i } elseif ($premierNouveau -lt 0) { $premierNouveau = $i }
}
if ($premierNouveau -ge 0 -and $premierNouveau -lt $dernierAncien) {
    Write-Host 'La mise en page a change : les messages sont republies dans l''ordre.'
    foreach ($cle in @($anciens.Keys)) {
        [void](Send-Discord 'DELETE' "$webhook/messages/$($anciens[$cle])" $null)
        $anciens.Remove($cle)
        Save-Table $anciens $fichierMessages
        Start-Sleep -Milliseconds 500
    }
}
$crees = 0; $modifies = 0
foreach ($m in $messages) {
    $contenu = @{ allowed_mentions = @{ parse = @() } }   # un pseudo ne peut jamais notifier quelqu'un
    if (-not $m.Titre) { $contenu.content = $m.Texte; $contenu.embeds = @() }      # message libre, sans date
    elseif ($Encadre) {
        $contenu.content = ''
        $contenu.embeds = @(@{ title = $m.Titre; description = $m.Texte; color = $m.Couleur; footer = @{ text = $date } })
    }
    else {
        # "##" = grand titre, "###" = titre moyen, "-#" = petite ligne grise
        $contenu.content = "## $($m.Titre)`n$($m.Texte)`n-# $date"
        $contenu.embeds = @()
    }
    $ok = $null
    if ($anciens[$m.Cle]) { $ok = Send-Discord 'PATCH' "$webhook/messages/$($anciens[$m.Cle])" $contenu }
    if ($ok) { $modifies++ }
    else {
        $ok = Send-Discord 'POST' "${webhook}?wait=true" $contenu
        if (-not $ok) {
            Write-Host 'Ce webhook n''existe plus. Relance avec -Oublier pour en donner un autre.' -ForegroundColor Red
            exit 1
        }
        $anciens[$m.Cle] = [string]$ok.id
        $crees++
    }
    # Enregistre apres chaque envoi : une coupure ne creera pas de doublons
    Save-Table $anciens $fichierMessages
    Start-Sleep -Milliseconds 500
}
# Supprime nos messages devenus inutiles (metier vide, liste raccourcie)
foreach ($cle in @($anciens.Keys | Where-Object { $_ -notin $messages.Cle })) {
    [void](Send-Discord 'DELETE' "$webhook/messages/$($anciens[$cle])" $null)
    $anciens.Remove($cle)
    Save-Table $anciens $fichierMessages
    Start-Sleep -Milliseconds 500
}
Save-Table $anciens $fichierMessages
Write-Host "Discord : $crees message(s) cree(s), $modifies modifie(s)." -ForegroundColor Green
