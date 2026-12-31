-- Lider listesi oyun icinden ayarlanir: /defterdar lider ekle Ad
local LIDERLER = {}
-- raid filtresindeki secenekler (isim birebir eslesmeli)
local RAIDLER = { "Onyxia's Lair", "Hyjal Summit", "The Barrow Deeps" }
local MIN_KALITE = 4        -- 4 = epic
local GECMIS = 30 * 86400   -- senkronda son 30 gunde degisenler gider
local PREFIX = "Defterdar1"
local SATIR = 14
local PUAN = 5                -- SR'da roll atip kaybedene eklenen loot puani
local OFFICER = "Officer"      -- senkrona girebilecek en dusuk rutbenin tam adi; herkeste ayni olmali
local TURLER = { "SR", "MS", "OS", "DE" }   -- soft reserve, main spec, off spec, disenchant

-- ---------- Isimler ----------
-- Forever'da realm yok, soyad var. UnitName soyadi ikinci deger olarak verir; baska yerlerde
-- "Ad Soyad", "Ad-Soyad" ya da sonunda sunucu etiketi gorulebilir. Addon hep "Ad Soyad" saklar.
local function isServer(text)
  local server = (GetRealmName and GetRealmName() or ""):gsub("[%s%-]", ""):lower()
  return server ~= "" and text:gsub("[%s%-]", ""):lower() == server
end

local function shortName(raw)
  local name = strtrim(raw)
  local before, after = name:match("^(.+)%-([^%-]+)$")
  if after and isServer(after) then name = before end
  if not name:find(" ", 1, true) then name = name:gsub("%-", " ", 1) end
  return name
end

local function unitName(unit)
  local first, last = UnitName(unit)
  if not first or (issecretvalue and (issecretvalue(first) or issecretvalue(last))) then return end
  if last and last ~= "" and not isServer(last) and not first:find("[%s%-]") then return first .. " " .. last end
  return shortName(first)
end

local function me()
  return unitName("player") or "?"
end

-- fisilti hedefi "Ad-Soyad" ister
local function whisperName(name)
  return (name:gsub(" ", "-", 1))
end

-- ---------- Demo modu (/defterdar demo) ----------
-- Hayali kayitlar, reserve listesi ve grup yalnizca bu tabloda durur: kaydedilen veriye yazilmaz,
-- demo acikken sohbete ve diger officer'lara hicbir sey gitmez
local demo, demoRolls, stopDemo

local function book() return demo and demo.records or DefterdarKarakter.kayitlar end
local function srList() if demo then return demo.sr end return DefterdarKarakter.sr end
local function raidName() return demo and demo.raid or (GetInstanceInfo()) end

local queue, queued, lastRequest, heard = {}, {}, {}, {}

-- oncelik 0: yanit ve ozetler ; 1: yeni olaylar (dusen item, duzeltme, puan) ; 2: gecmis
local function enqueue(msg, to, level)
  if demo then return end
  local key = to .. "\t" .. msg
  if queued[key] then return end   -- ayni mesaj zaten bekliyor
  queued[key] = true
  level = level or 1
  local at = #queue + 1
  while at > 1 and queue[at - 1][4] > level do at = at - 1 end
  table.insert(queue, at, { msg, to, key, level })
end

local function dequeue()
  queued[table.remove(queue, 1)[3]] = nil
end

-- Mesajlar sadece listedeki liderlere fisiltiyla gider
local function push(msg, to)
  if to then enqueue(msg, to, 2) return end
  for name in pairs(LIDERLER) do
    if name ~= me() then enqueue(msg, name) end
  end
end

-- guild'deki tam ad, cevrimici mi, rutbe sirasi (0 = Guild Master)
local function member(name)
  for k = 1, GetNumGuildMembers() do
    local full, _, rank, _, _, _, _, _, online = GetGuildRosterInfo(k)
    if full and shortName(full) == name then return full, online and true or false, rank end
  end
end

-- guild listesindeki rutbeler: sira -> ad
local function ranks()
  local out = {}
  for k = 1, GetNumGuildMembers() do
    local _, rankName, rank = GetGuildRosterInfo(k)
    if rank then out[rank] = rankName end
  end
  return out
end

-- bu adda rutbe yoksa yalnizca Guild Master
local function rankLimit()
  for rank, rankName in pairs(ranks()) do
    if strtrim(rankName):lower() == OFFICER:lower() then return rank end
  end
  return 0
end

-- nil: uygun ; "guild": guild'de yok ; "rank": rutbesi yetersiz
local function blocked(name)
  if not IsInGuild() then return "guild" end
  if GetNumGuildMembers() == 0 then return end   -- guild listesi henuz gelmedi
  local full, _, rank = member(name)
  if not full then return "guild" end
  if rank > rankLimit() then return "rank" end
end

-- cevrimdisi birine fisildamamak icin guild listesinden bak
local function target(name)
  if blocked(name) then return end
  local full, online = member(name)
  if full and (online or GetTime() - (heard[name] or -999) < 120) then return whisperName(name) end
end

local EN = {
  ["%s - DE edilecek, materyaller için roll atın"] = "%s - to be disenchanted, roll for the materials", ["DE için ver"] = "Give for disenchanting",
  ["Item'i kim DE edecek?"] = "Who disenchants the item?", ["Raidde enchanter bulunamadı, herkes listelendi"] = "No enchanter found in the raid, showing everyone",
  ["Defterdar: guild'de %d enchanter: %s"] = "Defterdar: %d enchanters in the guild: %s",
  ["Defterdar: savaşta fısıldanamadı, %s kişisine sen söyle: %s"] = "Defterdar: could not whisper in combat, please tell %s: %s",
  ["[Defterdar] %s DE için sana verildi, materyaller senin."] = "[Defterdar] %s was given to you to disenchant, the materials are yours.",
  ["[Defterdar] %s DE için sana verildi. Materyalleri kazanan: %s"] = "[Defterdar] %s was given to you to disenchant. The materials go to: %s",
  ["[Defterdar] %s materyallerini kazandın. Item DE için şu kişiye verildi: %s"] = "[Defterdar] You won the materials of %s. The item was given to: %s",
  ["Bütün raid"] = "Whole raid", ["Yalnızca enchanter'lar"] = "Enchanters only", ["Kazanana ver"] = "Give to the winner", ["daha önce seçildi"] = "chosen before", ["Materyaller: %s"] = "Materials: %s",
  ["Kayıt: |cffffaa33Sorulur|r"] = "Logging: |cffffaa33Ask|r", ["Loot kaydı"] = "Loot logging",
  ["Defterdar: kayıt, raide girince sorulur. Ayarlar'dan değiştirebilirsin"] = "Defterdar: you will be asked when you enter a raid. You can change this in the settings",
  ["Defterdar: bekleyen %d item kaydedildi"] = "Defterdar: %d waiting items logged",
  ["Defterdar: kayıt KAPALI. Açmak için minimap butonuna sağ tıkla, item düşünce yeniden sorulur"] = "Defterdar: logging is OFF. Right-click the minimap button to turn it on, you will be asked again when loot drops",
  ["Kayıt kapalı. %s kaydedilsin mi?"] = "Logging is off. Log %s?", ["%d item cevabını bekliyor"] = "%d items are waiting for your answer",
  ["Cevabın bu raid gecesi için geçerli."] = "Your answer counts for this raid night.", ["Raide girince loot kaydını sor"] = "Ask about logging when entering a raid",
  ["Defteri aktar"] = "Move the loot book", ["Eski ortak defter: %d kayıt, %d raid lideri"] = "Old shared book: %d records, %d raid leaders",
  ["Artık her karakterin defteri ayrı. Eski defter %s karakterine aktarılsın mı? Yalnızca raide girdiğin karakterde Evet de."] = "Each character now has its own book. Copy the old book to %s? Press Yes only on the character you raid with.",
  ["Daha önce %s karakterine aktarıldı."] = "Already copied to %s.",
  ["Defterdar: defter %s karakterine aktarıldı"] = "Defterdar: the book was copied to %s",
  ["Defterdar: bu karakter boş defterle başladı. Sonradan aktarmak için: /dd aktar"] = "Defterdar: this character starts with an empty book. To copy the old one later: /dd aktar",
  ["Defterdar: bu karakterin defteri ayrı ve boş. Eski defteri buraya almak için: /dd aktar"] = "Defterdar: this character has its own, empty book. To copy the old one here: /dd aktar",
  ["Defterdar: aktarılacak eski defter yok"] = "Defterdar: there is no old book to copy",
  ["Kaydedilecek Item'ler"] = "Always Logged Items", ["Item ID veya Item Link"] = "Item ID or item link",
  ["Mor item'ler zaten kaydedilir. Buraya ayrıca kaydedilecek yeşil ve mavileri ekle."] = "Epic items are always logged. Add the green and blue items to log as well.",
  ["Birden çok ID'yi virgülle ayır"] = "Separate several IDs with commas", ["Bulunamadı: %s"] = "Not found: %s",
  ["Listeyi kopyala"] = "Copy list", ["Ctrl+C ile kopyala, diğer officer'lar buraya yapıştırsın"] = "Copy with Ctrl+C, other officers paste it here",
  ["Defterdar: roll gizlendi ama sürüyor, geri açmak için yeşil %s butonuna bas"] = "Defterdar: roll hidden but still running, press the green %s button to bring it back",
  ["Defterdar: loot ekranı gizlendi, hiçbir şey silinmedi. Geri açmak için bosa tıkla ya da /dd loot yaz"] = "Defterdar: loot window hidden, nothing was removed. To bring it back, open the corpse again or type /dd loot",
  ["Roll'u sil"] = "Discard rolls", ["Bu item için atılan %d roll silinecek, emin misin?"] = "%d rolls for this item will be discarded. Are you sure?",
  ["Defterdar: bekleyen item yok"] = "Defterdar: no items waiting",
  ["Demo modu"] = "Demo mode", ["Demoyu kapat"] = "Close demo",
  ["Defterdar: demo açıkken yedek alınamaz, önce demoyu kapat"] = "Defterdar: no backup while the demo is on, close the demo first",
  ["Defterdar: demo kapandı, kendi kayıtların geri geldi"] = "Defterdar: demo closed, your own records are back",
  ["Defterdar: demo raid grubundayken açılamaz"] = "Defterdar: the demo cannot start while you are in a raid group",
  ["Defterdar: DEMO AÇIK - her şey uydurma, kimseye gitmez. SR'a bas, istersen /roll ile katıl"] = "Defterdar: DEMO ON - everything is made up and nothing is sent. Press SR, and /roll to join in",
  ["Defterdar: kayıtları, kaybedenleri ve puanları görmek için: /dd"] = "Defterdar: to see records, losses and points: /dd",
  ["Defterdar: bir hafta ileri: /dd demo raid ; kapatmak için: /dd demo"] = "Defterdar: skip one week: /dd demo raid ; to close: /dd demo",
  ["Defterdar: demo, yeni raid. Verdiğin puanlar artık roll'lara eklenir"] = "Defterdar: demo, new raid. Points you gave now count on rolls",
  ["Kaybedenleri temizle"] = "Clear losses", ["%d kayıp listeden silinecek, emin misin?"] = "%d losses will be removed. Are you sure?",
  ["Verilen puanlar korunur."] = "Points already given are kept.", ["Dikkat: %d kaybın puanı verilmedi, puansız silinecek!"] = "Careful: %d losses have no points yet and will be removed without them!",
  ["Sonuç: "] = "Result: ", ["Sonuç (eşitlik): "] = "Result (tie): ",
  ["verildi"] = "given", ["Hepsine ver (%d)"] = "Give to all (%d)", ["+%d ver"] = "Give +%d",
  ["%d kayıp, %d kişi, %d puan bekliyor"] = "%d losses, %d players, %d awaiting points",
  ["Kaybedenler"] = "SR Losses", ["Loot Puanı"] = "Loot Points", ["Puan"] = "Points", ["Loot Puanı: %d"] = "Loot Points: %d",
  ["Puanı olan kimse yok"] = "Nobody has points", ["%d kişi"] = "%d players", ["Son değişiklik"] = "Last change",
  ["SR Kaybedenler"] = "SR Losses", ["Raid Özeti"] = "Raid Summary", ["Kazanan"] = "Winner", ["Roll"] = "Roll",
 ["Kayıp yok"] = "No losses recorded",
  ["Bir raid seç, listesi Excel biçiminde açılır"] = "Pick a raid to open its list in the Excel format", ["%d item"] = "%d items",
  [" (%d sn)"] = " (%d s)", ["Roll kapandı"] = "Roll closed", ["Herkes attı, roll kapandı"] = "Everyone rolled, roll closed",
  ["Süre %d saniye uzadı"] = "%d more seconds", ["kapandı"] = "closed", ["geç kaldı"] = "too late", ["+10 sn"] = "+10 s",
  ["Roll süresi (saniye)"] = "Roll time (seconds)", ["Süresiz"] = "No limit",
  ["Defterdar: defterden silindi: %s - [%s]"] = "Defterdar: deleted: %s - [%s]",
  ["Veri yok"] = "No data",
  ["Bu filtrelere uyan kayıt yok"] = "No records match these filters",
  ["Roll: %s"] = "Roll: %s",
  ["bekleniyor"] = "waiting",
  ["henüz roll yok"] = "no rolls yet",
  ["%d geçersiz roll"] = "%d invalid rolls",
  ["Ver"] = "Give",
  ["Eşitlik rollu"] = "Tie roll",
  ["  (eşit)"] = "  (tie)",
  ["SR yok"] = "no SR",
  ["1-100 değil"] = "not 1-100",
  ["ikinci roll"] = "second roll",
  ["grupta yok"] = "not in group",
  ["bu itemi aldı"] = "already won this item",
  ["eşitlikte değil"] = "not in the tie",
  ["%s - eşitlik: %s - tekrar roll atın"] = "%s - tie: %s - please roll again",
  ["Item ver"] = "Give item",
  ["%s bu kişiye verilsin mi?"] = "Give %s to this player?",
  ["Defterdar: önce cesedi açıp loot penceresini aç"] = "Defterdar: open the corpse first so the loot window is up",
  ["Defterdar: %s aday listesinde yok, uzakta ya da çevrimdışı olabilir"] = "Defterdar: %s is not an eligible candidate, maybe too far away or offline",
  ["Defterdar: bu grupta Master Loot kullanılamıyor, itemi oyunun menüsünden ver"] = "Defterdar: Master Loot is not available here, hand the item out with the game's own menu",
  ["%s - SR (%d): %s - roll atın"] = "%s - SR (%d): %s - please roll",
  ["%s - SR: %s"] = "%s - SR: %s",
  ["%s - SR yok, MS roll atın"] = "%s - no SR, roll for MS",
  ["%s - MS roll atın"] = "%s - roll for MS",
  ["%s - MS yok, OS roll atın"] = "%s - no MS, roll for OS",
  ["Defterdar: şu an sohbete yazılamıyor, savaş bitince tekrar dene"] = "Defterdar: chat is locked right now, try again after the fight",
  ["SR'li itemleri otomatik duyur (Raid Lideriyken)"] = "Announce reserved items automatically (as raid leader)",
  [" (grupta yok)"] = " (not in group)",
  ["Listeyi aktar"] = "Import",
  ["Listeyi sil"] = "Clear list",
  ["softres.it > Gargul Export metnini Ctrl+V ile yapıştır"] = "Paste the softres.it > Gargul Export text with Ctrl+V",
  ["Liste okunamadı: Gargul ya da CSV metnini aynen yapıştır"] = "Could not read the list: paste the Gargul or CSV text as is",
  ["%d oyuncu, %d reserve - %s"] = "%d players, %d reserves - %s",
  ["  |  gruptaki %d kişiden %d eşleşti"] = "  |  %d in group, %d matched",
  ["Liste 24 saati geçti, yenisini yapıştır"] = "List is older than 24 hours, paste a new one",
  ["Düşen itemler"] = "Dropped items",
  ["reserve yok"] = "no reserves",
  [" (daha önce aldı)"] = " (already got it)",
  ["Hard reserve"] = "Hard reserve",
  ["%s: rütbesi %s altında, eklenmedi"] = "%s: rank is below %s, not added",
  ["  (rütbe yetersiz)"] = "  (rank too low)", ["rütbesi yetersiz"] = "rank too low",
  ["Son değiştiren: "] = "Last changed by: ", ["son değiştiren: "] = "last changed by: ",
  ["Defterdar: %s, %s - [%s] kaydını defterden sildi"] = "Defterdar: %s deleted the record %s - [%s]",
  ["Önce bir guild'de olmalısın"] = "You need to be in a guild first",
  ["Guild listesi yükleniyor, birazdan tekrar dene"] = "Guild list is still loading, try again shortly",
  ["%s guild'de bulunamadı, eklenmedi"] = "%s is not in the guild, not added",
  ["  (guild'de yok)"] = "  (not in guild)",
  ["Tür seç"] = "Choose type",
  ["Sonra"] = "Later",
  ["Loot düşünce tür sor (SR, MS, OS, DE)"] = "Ask for type when loot drops (SR, MS, OS, DE)",
  ["Türsüz: %d"] = "No type: %d",
  ["Tümünü göster"] = "Show all",
  ["Geri al: %s - %s"] = "Undo: %s - %s",
  ["Kuyrukta bekleyen: %d"] = "Waiting in queue: %d",
  ["Ayarlar'dan officer ekle"] = "Add officers in Settings",
  ["guild'de bulunamadı"] = "not found in guild",
  ["çevrimdışı"] = "offline",
  ["çevrimiçi"] = "online",
  ["henüz yanıt yok"] = "no reply yet",
  ["son yanıt: "] = "last reply: ",
  ["az önce"] = "just now",
  ["%d dk önce"] = "%d min ago",
  ["%d saat önce"] = "%d h ago",
  ["%d gün önce"] = "%d days ago",
  ["Defterdar: TEST AÇIK - yeşil ve üstü her loot kaydedilir"] = "Defterdar: TEST ON - all loot of green quality or better is logged",
  ["Defterdar: test kapalı"] = "Defterdar: test off",
  ["Kayıt: |cffff5555Kapalı|r"] = "Logging: |cffff5555Off|r",
  ["Kayıt: |cff55dd55Açık|r"] = "Logging: |cff55dd55On|r",
  ["Açık"] = "On",
  ["Kapalı"] = "Off",
  ["Ocak"] = "January",
  ["Şubat"] = "February",
  ["Mart"] = "March",
  ["Nisan"] = "April",
  ["Mayıs"] = "May",
  ["Haziran"] = "June",
  ["Temmuz"] = "July",
  ["Ağustos"] = "August",
  ["Eylül"] = "September",
  ["Ekim"] = "October",
  ["Kasım"] = "November",
  ["Aralık"] = "December",
  ["Pt"] = "Mo",
  ["Sa"] = "Tu",
  ["Ça"] = "We",
  ["Pe"] = "Th",
  ["Cu"] = "Fr",
  ["Ct"] = "Sa",
  ["Pz"] = "Su",
  ["Toplam"] = "Total",
  ["Etiketsiz"] = "Untagged",
  ["Son loot: "] = "Last loot: ",
  ["Yedek"] = "Backup",
  ["Yedek Al"] = "Create backup",
  ["Yedekten Yükle"] = "Restore",
  ["%d kayıt - Ctrl+C ile kopyalayıp bir dosyaya kaydet"] = "%d records - copy with Ctrl+C and save to a file",
  ["%d satır okundu, %d yeni, %d geri geldi, %d hatalı"] = "%d lines read, %d new, %d restored, %d invalid",
  ["Yedeği Ctrl+V ile yapıştırıp Yedekten Yükle'ye bas"] = "Paste your backup with Ctrl+V, then press Restore",
  ["Ekle"] = "Add",
  ["Raid Item Geçmişi"] = "Raid Item History", ["Tema"] = "Theme", ["Klasik"] = "Classic", ["Modern"] = "Modern",
  ["Ara (Karakter Adı veya Item)"] = "Search (character or item)",
  ["Senkron"] = "Sync", ["Senkron et"] = "Sync",
  ["Kaydı sil"] = "Delete record",
  ["Bu kayıt silinecek, emin misin?"] = "This record will be deleted. Are you sure?",
  ["Evet"] = "Yes",
  ["Hayır"] = "No",
  ["Dışa aktar"] = "Export",
  ["Ctrl+C ile kopyala (Ctrl+A hepsini seçer)"] = "Copy with Ctrl+C (Ctrl+A selects all)",
  ["Başlangıç"] = "From",
  ["Bitiş"] = "To",
  ["Karakter"] = "Character",
  ["Tarih"] = "Date",
  ["Tür"] = "Type",
  ["Raid Lideri"] = "Raid Leader",
  ["Tıkla: oyuncu özeti"] = "Click: player summary",
  ["Değiştir"] = "Edit",
  ["Sil"] = "Delete",
  ["Kaydı düzenle"] = "Edit record",
  ["Kayıt Ekle"] = "Add record",
  ["+ Kayıt Ekle"] = "+ Add record",
  ["Karakter Adı-Soyadı"] = "Character Name",
  ["Item Adı / ID"] = "Item Name / ID",
  ["Tarih (yeni kayıt)"] = "Date (new record)",
  ["Tür seçmelisin"] = "Choose a type",
  ["Defterdar: oyuncu ve item gerekli"] = "Defterdar: character and item are required",
  ["Kaydet"] = "Save",
  ["Vazgeç"] = "Cancel",
  ["Tüm Raidler"] = "All raids",
  ["Temizle"] = "Clear",
  ["Tarih gg.aa.yyyy şeklinde olmalı"] = "Date must be dd.mm.yyyy",
  ["%d Kayıt"] = "%d records",
  ["  |  %d-%d arası"] = "  |  showing %d-%d",
  ["Son 5 gün"] = "Last 5 days",
  ["Son 3 gün"] = "Last 3 days",
  ["Tümü"] = "All",
  ["Ayarlar"] = "Settings",
  ["Minimap Butonu"] = "Minimap button",
  ["Item Tooltip'inde daha önce alanları göster"] = "Show previous winners in item tooltips",
  ["Item Tooltip'inde gösterilecek kayıt sayısı"] = "Number of records shown in item tooltips",
  ["Minimap butonu kapalıyken /defterdar ile açabilirsin."] = "With the minimap button hidden, open with /defterdar.",
  ["Raid Liderleri (Karakter Adı ve Soyadı)"] = "Raid leaders (character first and last name)",
  ["Yoksayılan Item (ID veya Item Link)"] = "Ignored items (ID or item link)",
  ["Yedek Al / Yedekten Yükle"] = "Backup / restore",
  ["alanlar"] = "looted by",
  ["Tıkla: aç / kapat"] = "Click: open / close",
  ["Sağ tık: kayıt aç / kapat"] = "Right click: logging on / off",
  ["Defterdar: loot kaydı KAPALI, açmak için /defterdar"] = "Defterdar: loot logging is OFF, type /defterdar to turn it on",
  ["Defterdar liderleri: "] = "Defterdar leaders: ",
  ["Dil"] = "Language",
  ["Parti Davet"] = "Party Invite",
  ["Kura listesini yapıştır"] = "Paste the raffle list",
  ["Liste yapıştır"] = "Paste list",
  ["Listeyi oku"] = "Read list",
  ["Siteden kopyala, Ctrl+V ile yapıştır"] = "Copy from the site, paste with Ctrl+V",
  ["\"Ad Soyad\" bulunamadı"] = "No \"First Last\" found",
  ["Defterdar: okunamayan satır: %s"] = "Defterdar: could not read line: %s",
  ["Durum"] = "Status",
  ["Davet"] = "Invite",
  ["Sorgula"] = "Check",
  ["Davet et"] = "Invite",
  ["Fısılda"] = "Whisper",
  ["O saatteki durum. Yeniden sormak için tıkla"] = "Status at that time. Click to check again",
  ["Grupta"] = "In group",
  ["|cffffd100Davet gitti|r"] = "|cffffd100Invited|r",
  ["|cffff5555Reddetti|r"] = "|cffff5555Declined|r",
  ["|cffffaa33Başka grupta|r"] = "|cffffaa33In another group|r",
  ["|cffffaa33Cevap yok|r"] = "|cffffaa33No answer|r",
  ["%d kişi   |   online %d   |   grupta %d"] = "%d players   |   online %d   |   in group %d",
  ["Liste boş: kura sitesinden kopyalayıp Liste yapıştır'a bas"] = "Empty list: copy it from the raffle site and press Paste list",
  ["Önceki sorgunun cevabı bekleniyor"] = "Waiting for the previous check",
  ["Cevap gelmedi, birkaç saniye sonra tekrar dene"] = "No answer, try again in a few seconds",
  ["Soruluyor: %s"] = "Checking: %s",
  ["Davet için raid lideri ya da assistant olmalısın"] = "You must be raid leader or assistant to invite",
  ["Davet için parti lideri olmalısın"] = "You must be party leader to invite",
  ["Defterdar: yeni grup kurulunca loot Group Loot'a döner, Master Loot'u yeniden seç"] = "Defterdar: a new group resets loot to Group Loot, set Master Loot again",
  ["Defterdar: demo açıkken Parti Davet açılmaz, önce demoyu kapat"] = "Defterdar: Party Invite is off during the demo, close the demo first",
}

-- bazi yazi tiplerinde s ve g'nin Turkce halleri yok, kutu gorunur. Harf varsa genisligi
-- noktasiz haliyle aynidir, kutununki farklidir ; harf yoksa yerine duz s ve g yazilir
local DUZ = { ["ş"] = "s", ["ğ"] = "g", ["Ş"] = "S", ["Ğ"] = "G" }
local eksik, olcu
local function plainText(text)
  if not text:find("[\196\197]") then return text end
  if eksik == nil then
    olcu = olcu or UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local function width(char)
      olcu:SetText(char:rep(10))
      return olcu:GetStringWidth() or 0
    end
    local s, g = width("s"), width("g")
    if s > 0 then eksik = math.abs(width("ş") - s) > 1 or math.abs(width("ğ") - g) > 1 end
    olcu:SetText("")
    olcu:Hide()
  end
  if not eksik then return text end
  return (text:gsub("[\196\197][\128-\191]", DUZ))
end

local function T(text)
  return (DefterdarAyar and DefterdarAyar.dil == "en" and EN[text]) or plainText(text)
end

-- lideri guild listesinde arar; buyuk/kucuk harf farkini duzeltir, sorun varsa mesaj doner
local function addLeader(name)
  if not IsInGuild() then return T("Önce bir guild'de olmalısın") end
  local count = GetNumGuildMembers()
  if count == 0 then return T("Guild listesi yükleniyor, birazdan tekrar dene") end
  for k = 1, count do
    local full = GetGuildRosterInfo(k)
    local short = full and shortName(full)
    if short and short:lower() == shortName(name):lower() then
      if blocked(short) then
        return string.format(T("%s: rütbesi %s altında, eklenmedi"), short, OFFICER)
      end
      LIDERLER[short] = true
      return
    end
  end
  return string.format(T("%s guild'de bulunamadı, eklenmedi"), name)
end

local win, refresh, mini, recordButton
local lastStage = {}   -- item -> { son duyurulan asama, zaman }
local given = {}       -- item -> { "Ver" ile verilen kisi, asama, zaman }
local setLanguage, setTheme, openSettings, linkHooked, ask, drawAsk, dropTaken, toggleDemo
local deleted = {}   -- bu oturumda silinenler (geri al)
local testMode = false   -- /defterdar test ; kaydedilmez, /reload ile kapanir

-- kayit acik mi? raide girince sorulur, cevap o gece o raid icin gecerlidir
local gate = { held = {} }   -- held: cevap beklerken dusenler

local function recordState()
  local state = gate.state()
  if state == "out" then return T("Kayıt: |cffffaa33Sorulur|r") end
  return T(state and "Kayıt: |cff55dd55Açık|r" or "Kayıt: |cffff5555Kapalı|r")
end

-- menu butonu ve minimap sag tik ayni ayari degistirir (kaydedilir)
local function toggleRecording()
  local state = gate.state()
  if demo or state == "out" then
    if not demo then print(T("Defterdar: kayıt, raide girince sorulur. Ayarlar'dan değiştirebilirsin")) end
    return
  end
  if DefterdarAyar.raidSor then gate.set(not state) return end
  DefterdarKarakter.kapali = not DefterdarKarakter.kapali
  if recordButton then recordButton:SetText(recordState()) end
  print("Defterdar: loot " .. recordState())
end

-- uid, t=drop zamani, u=son degisiklik, d=silindi, m=elle eklendi,
-- i=item ID, op=ilk alan, p=su anki alan, r=raid, l=raid lideri, k=tur, n=item adi, b=son degistiren,
-- s=SR'da kaybedenler "Ad=roll;Ad=roll+puan@verildi" ; senkronda ayri mesajla gider
-- sep: senkronda sekme, yedekte ^
local function encode(e, sep)
  local parts = { "R", e.uid, e.t, e.u, e.d, e.m, e.i, e.op, e.p, e.r or "-", e.l or "-", e.k or "-", e.n, e.b or "-" }
  if sep == "^" then parts[15] = e.s or "" end
  for k, v in ipairs(parts) do parts[k] = tostring(v):gsub("[%^\t\r\n]", " ") end
  return table.concat(parts, sep)
end

local function decode(text, sep)
  local esc = sep == "^" and "%^" or sep
  local a = {}
  for part in (text .. sep):gmatch("([^" .. esc .. "]*)" .. esc) do a[#a + 1] = part end
  if #a < 13 or #a > 15 or a[1] ~= "R" or a[2] == "" or a[9] == "" or a[13] == "" then return end
  local r = { uid = a[2], t = tonumber(a[3]), u = tonumber(a[4]), d = tonumber(a[5]), m = tonumber(a[6]),
    i = tonumber(a[7]), op = a[8], p = a[9], r = a[10], l = a[11], k = a[12], n = a[13], b = a[14] or "-",
    s = a[15] ~= "" and a[15] or nil }
  if r.t and r.u and r.d and r.m and r.i then return r end
end

local function pack(e)
  return encode(e, "\t")
end

-- yoksayilan item'ler: anahtar item ID ya da kucuk harfli ad
local function ignored(id, name)
  return DefterdarKarakter.yoksay[tostring(id)] or DefterdarKarakter.yoksay[name:lower()]
end

-- kalitesi ne olursa olsun kaydedilecek item'ler (Ayarlar > Kaydedilecek Item'ler): id -> ad ya da true
local function pooled(id)
  return DefterdarKarakter.havuz[id] ~= nil
end

-- ---------- Soft reserve listesi (softres.it) ----------
local SR_OMUR = 24 * 3600   -- eski raidin listesi yanlis isaretlemesin

local function nameKey(name)
  return (name:lower():gsub("[%s%-']", ""))
end

local function srActive()
  return srList() and GetServerTime() - srList().t < SR_OMUR
end

-- "Death Knight" -> DEATHKNIGHT ; bilinmeyen sinif nil
local function classToken(class)
  local token = type(class) == "string" and class:upper():gsub("[%s_%-]", "")
  return token and RAID_CLASS_COLORS[token] and token or nil
end

-- gruptakilerin adlari ; ikinci deger ad -> sinif
local function groupNames()
  local out, classes = {}, {}
  if demo then
    for name, class in pairs(demo.group) do out[#out + 1], classes[name] = name, class end
    return out, classes
  end
  local unit = IsInRaid() and "raid" or "party"
  for k = 1, GetNumGroupMembers() do
    local name = unitName(unit .. k)
    if name then
      out[#out + 1] = name
      local _, class = UnitClass(unit .. k)
      if class and not (issecretvalue and issecretvalue(class)) then classes[name] = classToken(class) end
    end
  end
  if unit == "party" then
    local name, _, class = me(), UnitClass("player")
    out[#out + 1] = name
    classes[name] = classToken(class)
  end
  return out, classes
end

local function tint(name, token)
  local color = token and RAID_CLASS_COLORS[token]
  if not color then return name end
  return string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, name)
end

-- ad -> sinif: guild listesi (cevrimdisilar dahil) ve grup; 30 saniyede bir tazelenir
local classCache, classAt = {}, nil

-- ismi sinif renginde dondurur; sinif bilinmiyorsa oldugu gibi
local function painted(name)
  if not classAt or GetTime() - classAt > 30 then
    -- guild listesi henuz gelmediyse sonraki cagride tekrar dene
    if GetNumGuildMembers() > 0 or not IsInGuild() then classAt = GetTime() end
    for k = 1, GetNumGuildMembers() do
      local full, _, _, _, _, _, _, _, _, _, class = GetGuildRosterInfo(k)
      if full then classCache[nameKey(shortName(full))] = classToken(class) end
    end
    local _, classes = groupNames()
    for who, class in pairs(classes) do classCache[nameKey(who)] = class end
  end
  local key = nameKey(name)
  return tint(name, classCache[key] or (srList() and srList().classes and srList().classes[key]))
end

-- yalnizca ad yazan mesajlarda gruptaki tek "Ad Soyad" bulunur
local function identity(raw)
  local name = shortName(raw)
  if name:find(" ", 1, true) then return name end
  local match
  for _, full in ipairs((groupNames())) do
    if full:lower():match("^%S+") == name:lower() then
      if match then return name end   -- ayni adli iki kisi: belirsiz
      match = full
    end
  end
  return match or name
end

-- listedeki anahtar: tam ad; sitede soyad yazilmadiysa ve grupta o adla tek kisi varsa ilk ad
local function srKey(player, group)
  local full = nameKey(player)
  if srList().names[full] then return full end
  local first = nameKey(player:match("^%S+") or player)
  if not srList().names[first] then return end
  local same = 0
  for _, name in ipairs(group or groupNames()) do
    if nameKey(name:match("^%S+") or name) == first then same = same + 1 end
  end
  return same == 1 and first or nil
end

local function reserved(player, id)
  local who = srActive() and srList().items[id]
  local key = who and srKey(player)
  return key and who[key]
end

local function splitCSV(line)
  local out = {}
  line = line .. ","
  local at = 1
  while at <= #line do
    local value, stop
    if line:sub(at, at) == '"' then
      value, stop = line:match('^"(.-)"%s*,()', at)
    end
    if not stop then value, stop = line:match("^([^,]*),()", at) end
    out[#out + 1] = strtrim(value)
    at = stop
  end
  return out
end

-- "Gargul Export" (base64 + zlib + JSON) ya da CSV / Weakaura (ItemId ve Name sutunlari)
local function importSR(text)
  text = strtrim(text)
  local new = { t = GetServerTime(), names = {}, classes = {}, items = {}, hard = {}, players = 0, count = 0 }
  local function add(name, id, class)
    id = tonumber(id)
    name = type(name) == "string" and strtrim(name) or ""
    if not id or id <= 0 or name == "" then return end
    local key = nameKey(name)
    if not new.names[key] then new.names[key] = name new.players = new.players + 1 end
    new.classes[key] = new.classes[key] or classToken(class)
    new.items[id] = new.items[id] or {}
    if not new.items[id][key] then new.items[id][key] = true new.count = new.count + 1 end
  end
  if text:find(",", 1, true) then
    local nameCol, idCol, classCol
    for line in text:gmatch("[^\r\n]+") do
      local cols = splitCSV(line)
      if not nameCol then
        for k, v in ipairs(cols) do
          v = v:lower():gsub("[%s_]", "")
          if v == "name" then nameCol = k elseif v == "itemid" then idCol = k elseif v == "class" then classCol = k end
        end
        if not (nameCol and idCol) then return false end
      else
        add(cols[nameCol], cols[idCol], classCol and cols[classCol])
      end
    end
  else
    local ok, data = pcall(function()
      local packed = C_EncodingUtil.DecodeBase64((text:gsub("%s", "")))
      return C_EncodingUtil.DeserializeJSON(C_EncodingUtil.DecompressString(packed, Enum.CompressionMethod.Zlib))
    end)
    if not ok or type(data) ~= "table" or type(data.softreserves) ~= "table" then return false end
    for _, entry in pairs(data.softreserves) do
      if type(entry) == "table" and type(entry.items) == "table" then
        for _, it in pairs(entry.items) do add(entry.name, type(it) == "table" and it.id or it, entry.class) end
      end
    end
    for _, entry in pairs(type(data.hardreserves) == "table" and data.hardreserves or {}) do
      local id = type(entry) == "table" and tonumber(entry.id)
      if id and id > 0 then new.hard[id] = type(entry["for"]) == "string" and entry["for"] or "" end
    end
  end
  if new.count == 0 and not next(new.hard) then return false end
  if demo then demo.sr = new else DefterdarKarakter.sr = new end
  return true
end

-- ---------- Loot puani ----------
-- Puan kendiliginden verilmez: Kaybedenler'de "+5 ver" denince kayba "@zaman" eklenir.
-- toplam = son elle ayar (k = "LP" kaydi, n = deger) + sonradan verilen kayiplar ; SR ile item almak sifirlar
-- raid gecesi: 06:00'dan once dusen item onceki gunun raidine sayilir (21:00 - 02:00 tek raid)
local function nightOf(t)
  return date("%Y%m%d", t - 6 * 3600)
end

-- handle(ad, roll, puan, verilme zamani ya da nil)
local function eachLoss(e, handle)
  for name, value, bonus, given in (e.s or ""):gmatch("([^=;]+)=(%d+)%+?(%d*)@?(%d*)") do
    if tonumber(value) > 0 then handle(name, tonumber(value), tonumber(bonus) or 0, tonumber(given)) end
  end
end

-- kisi -> SR ile aldigi son item'in zamani
local function lastWins()
  local out = {}
  for _, e in ipairs(book()) do
    if e.d == 0 and e.k == "SR" then
      local key = nameKey(e.p)
      out[key] = math.max(out[key] or 0, e.t)
    end
  end
  return out
end

-- raid, night: verilirse o raiddeki kayiplar sayilmaz (puan bir sonraki raidde gecer)
local function lootPoints(raid, night)
  local wins, out = lastWins(), {}
  local function at(name, t)
    local key = nameKey(name)
    out[key] = out[key] or { p = name, points = 0, t = t, set = 0 }
    return out[key]
  end
  for _, e in ipairs(book()) do
    if e.d == 0 and e.k == "LP" and e.t > (wins[nameKey(e.p)] or 0) then
      local one = at(e.p, e.t)
      -- s: raid surerken temizlendiyse o raidde gecerli olan puan (yenisi sonraki raidde baslar)
      local tonight = raid and e.r == raid and nightOf(e.t) == night and tonumber(e.s)
      if e.t >= one.set then one.set, one.points, one.t = e.t, tonight or tonumber(e.n) or 0, e.t end
    end
  end
  for _, e in ipairs(book()) do
    if e.d == 0 and e.k ~= "LP" and not (raid and e.r == raid and nightOf(e.t) == night) then
      eachLoss(e, function(name, _, _, given)
        if not given or e.t <= (wins[nameKey(name)] or 0) then return end
        local one = at(name, given)
        if given > one.set then one.points, one.t = one.points + PUAN, math.max(one.t, given) end
      end)
    end
  end
  return out
end

-- su an icinde olunan raidde roll'a eklenecek puan
local function bonusOf(name, all)
  all = all or lootPoints(raidName(), nightOf(GetServerTime()))
  local one = all[nameKey(name)]
  return one and one.points or 0
end

-- item'i reserve edenler sinif renginde: once oyundaki, yoksa sitedeki sinif ; donen: tek satir yazi, kisi sayisi, satir satir liste
local function reservers(id)
  if not srActive() then return "", 0, {} end
  local hard = srList().hard[id]
  local group, classes = groupNames()
  local present, had, class = {}, {}, {}
  for _, name in ipairs(group) do
    local key = srKey(name, group)
    if key then present[key], class[key] = true, classes[name] end
  end
  for _, e in ipairs(book()) do
    if e.i == id and e.d == 0 and e.k ~= "DE" then   -- parcalanan item alinmis sayilmaz
      local key = srKey(e.p, group)
      if key then had[key] = true end
    end
  end
  local out = {}
  local points = lootPoints(raidName(), nightOf(GetServerTime()))
  for key in pairs(srList().items[id] or {}) do
    local token = class[key] or (srList().classes and srList().classes[key])
    local name = tint(srList().names[key], token)
    local bonus = bonusOf(srList().names[key], points)
    if bonus > 0 then name = name .. " |cff55dd55+" .. bonus .. "|r" end
    if had[key] then name = name .. "|cffffaa33" .. T(" (daha önce aldı)") .. "|r" end
    if #group > 1 and not present[key] then name = name .. "|cff7a8090" .. T(" (grupta yok)") .. "|r" end
    out[#out + 1] = { key = key, name = name }
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  local names = {}
  for k, one in ipairs(out) do names[k] = one.name end
  local text = table.concat(names, ", ")
  if hard then
    local line = "|cffff5555" .. T("Hard reserve") .. (hard ~= "" and ": " .. hard or "") .. "|r"
    text = line .. (text ~= "" and "  " .. text or "")
    table.insert(names, 1, line)
  end
  return text, #out, names
end

local function find(r)
  for _, e in ipairs(book()) do
    if e.uid == r.uid then return e end
  end
  if r.m == 1 then return end
  -- iki liderin ayni dropu ayri ayri kaydetmesi
  for _, e in ipairs(book()) do
    if e.m == 0 and e.op == r.op and e.i == r.i and math.abs(e.t - r.t) < 120 then
      -- DE edilen kopya ile ayni kisinin MS ya da OS ile aldigi kopya ayri seylerdir
      local de = e.d == 1 and e.k == "DE" or r.d == 1 and r.k == "DE"
      local other = e.d == 1 and e.k == "DE" and r.k or e.k
      if not de or (other or "-") == "-" or other == "DE" then return e end
    end
  end
end

-- baska bir officer kayit silince haber ver (dakikada en fazla 5 satir)
local noticeAt, notices = 0, 0
local function noticeDelete(r)
  if GetServerTime() - noticeAt > 60 then noticeAt, notices = GetServerTime(), 0 end
  notices = notices + 1
  if notices <= 5 then
    print(string.format(T("Defterdar: %s, %s - [%s] kaydını defterden sildi"), r.b or "-", r.p, r.n))
  end
end

local function merge(r)
  local e = find(r)
  if not e then
    table.insert(book(), r)
  else
    local uid = e.uid < r.uid and e.uid or r.uid
    -- secilmis tur, "-" ile ezilmez
    local tag = e.k or "-"
    if r.k ~= "-" and (tag == "-" or r.u > e.u) then tag = r.k end
    if r.u > e.u then
      if e.d == 0 and r.d == 1 and r.k ~= "DE" then noticeDelete(r) end   -- DE kaydi kendiliginden kalkar
      for k, v in pairs(r) do e[k] = v end
    end
    e.uid, e.k = uid, tag
  end
  if refresh then refresh() end
  drawAsk()
end

-- bir addon mesaji en fazla 255 bayt: kaybedenler parcalara bolunur
local function pushLosers(e, to)
  if not e.s then return end
  local total = math.max(1, math.ceil(#e.s / 110))
  for k = 1, total do
    push(table.concat({ "S", e.uid, e.t, e.u, e.i, e.op, k .. "/" .. total, e.s:sub((k - 1) * 110 + 1, k * 110) }, "\t"), to)
  end
end

local parts = {}   -- gelen parcalar: kayit -> { ... }

local function receiveLosers(sender, msg)
  local uid, t, u, id, op, k, total, text = msg:match("^S\t([^\t]*)\t(%d+)\t(%d+)\t(%d+)\t([^\t]*)\t(%d+)/(%d+)\t(.*)$")
  if not uid then return end
  k, total, u = tonumber(k), tonumber(total), tonumber(u)
  local key = sender .. uid .. u
  parts[key] = parts[key] or {}
  parts[key][k] = text
  for n = 1, total do if not parts[key][n] then return end end
  local whole = table.concat(parts[key])
  parts[key] = nil
  local e = find({ uid = uid, t = tonumber(t), i = tonumber(id), op = op, m = 0 })
  if e and (not e.s or u >= e.u) then
    e.s = whole
    if refresh then refresh() end
  end
end

local function publish(e)
  push(pack(e))
  pushLosers(e)
  if refresh then refresh() end
  drawAsk()
end

local function leader()
  if demo then return me() end
  for k = 1, GetNumGroupMembers() do
    if UnitIsGroupLeader("raid" .. k) then return unitName("raid" .. k) end
  end
end

local function create(t, id, player, name, manual, raid, lead, tag)
  local e = { uid = me() .. "-" .. t .. "-" .. math.random(100000),
    t = t, u = t, d = 0, m = manual, i = id, op = player, p = player, n = name, r = raid or "-", l = lead or "-", k = tag or "-", b = me() }
  if manual == 0 then
    local old = find(e)   -- diger officer'in kaydi once gelmis olabilir
    if old then
      if (old.k or "-") == "-" and e.k ~= "-" then
        old.k, old.b = e.k, e.b
        old.u = math.max(GetServerTime(), old.u + 1)
        publish(old)
      end
      return old
    end
  end
  table.insert(book(), e)
  publish(e)
  return e
end

-- DE edilen item deftere yazilmaz. Ayni raiddeki diger officer'lar item'in DE oldugunu bilmez ve
-- turu "-" olarak kaydeder: silinmis kayit gonderilir ki onlarda da kalksin
local function bury(t, id, player, name, raid, lead)
  local e = { uid = me() .. "-" .. t .. "-" .. math.random(100000),
    t = t, u = t + 60, d = 1, m = 0, i = id, op = player, p = player, n = name, r = raid or "-", l = lead or "-", k = "DE", b = me() }
  local old = find(e)
  if not old then
    table.insert(book(), e)
    publish(e)
  elseif (old.k or "-") == "-" then   -- ayni kisi ayni item'i az once MS ya da OS ile aldiysa o kayda dokunulmaz
    old.k, old.d, old.b = "DE", 1, me()
    old.u = math.max(GetServerTime(), old.t, old.u) + 60
    publish(old)
  end
end

local function change(e)
  e.u = math.max(GetServerTime(), e.u + 1)
  e.b = me()
  publish(e)
end

-- ---------- Senkron ----------
-- Butun gecmis yerine once ozet karsilastirilir:
--   H adet, toplam   -> "kayitlarimin ozeti bu"
--   E                <- ayni, is bitti
--   L parmak izleri  <- farkli: kayit basina 5 harf kimlik + 4 harf icerik
--   R / S            -> karsi tarafta olmayan ya da farkli kayitlar
--   G kimlikler      -> bende olmayan ya da farkli olanlari gonder
-- 1.7.3 ve oncesi H'yi tanimaz, yanit gelmezse eski yontem kullanilir: Q, P ve butun gecmis
local sendHistory, sync
local wire = { waiting = {}, modern = {}, asked = {} }   -- officer -> yanit bekleniyor / yeni surum / eski yontem soruldu

do   -- Lua bir dosyada en fazla 200 yerel ada izin verir: yardimcilar bu blokta kalir
local HARF = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
local lists = {}   -- gelen parmak izleri: officer -> parcalar

local function hash(text)
  local h = 7
  for k = 1, #text do h = (h * 131 + text:byte(k)) % 1073741789 end
  return h
end

local function short(number, size)
  local out = ""
  for _ = 1, size do
    local digit = number % 64
    out = HARF:sub(digit + 1, digit + 1) .. out
    number = (number - digit) / 64
  end
  return out
end

-- gun basina yuvarlanir ki iki taraf ayni araligi karsilastirsin
local function recent(e)
  local now = GetServerTime()
  return e.u > now - now % 86400 - GECMIS
end

local function idOf(e) return short(hash(e.uid), 5) end
local function printOf(e) return short(hash(encode(e, "^")), 4) end

local function summary()
  local count, sum = 0, 0
  for _, e in ipairs(book()) do
    if recent(e) then count, sum = count + 1, (sum + hash(encode(e, "^"))) % 1073741789 end
  end
  return count .. "\t" .. sum
end

local function sendRecord(e, to)
  push(pack(e), to)
  pushLosers(e, to)
end

sendHistory = function(to)
  for _, e in ipairs(book()) do
    if recent(e) then sendRecord(e, to) end
  end
end

-- uzun listeyi 255 bayta sigan parcalara boler
local function sendParts(head, items, per, to)
  local total = math.max(1, math.ceil(#items / per))
  for k = 1, total do
    enqueue(head .. "\t" .. k .. "/" .. total .. "\t" .. table.concat(items, "", (k - 1) * per + 1, math.min(#items, k * per)), to, 0)
  end
end

local function sendList(to)
  local items = {}
  for _, e in ipairs(book()) do
    if recent(e) then items[#items + 1] = idOf(e) .. printOf(e) end
  end
  sendParts("L\t" .. math.random(9999), items, 25, to)
end

local function onList(sender, msg)
  local round, k, total, text = msg:match("^L\t(%d+)\t(%d+)/(%d+)\t(.*)$")
  if not round then return end
  local one = lists[sender]
  if not one or one.round ~= round then
    one = { round = round, n = 0 }
    lists[sender] = one
  end
  k, total = tonumber(k), tonumber(total)
  if not one[k] then one[k], one.n = text, one.n + 1 end
  if one.n < total then return end
  lists[sender] = nil
  local theirs = {}
  for id, print4 in table.concat(one, "", 1, total):gmatch("(.....)(....)") do theirs[id] = print4 end
  -- farkli olan iki yone de gider: hangisinin gecerli oldugunu merge secer
  for _, e in ipairs(book()) do
    local id = idOf(e)
    if theirs[id] == printOf(e) then
      theirs[id] = nil
    elseif theirs[id] or recent(e) then
      sendRecord(e, sender)
    end
  end
  local want = {}
  for id in pairs(theirs) do want[#want + 1] = id end
  if #want > 0 then sendParts("G", want, 45, sender) end
end

local function onWanted(sender, msg)
  local want = {}
  for id in (msg:match("^G\t%d+/%d+\t(.*)$") or ""):gmatch(".....") do want[id] = true end
  for _, e in ipairs(book()) do
    if want[idOf(e)] then sendRecord(e, sender) end
  end
end

-- yeni surumun mesajlari ; baska bir mesajsa nil doner
wire.receive = function(sender, msg)
  local kind = msg:match("^([HLG])\t") or msg == "E" and msg
  if not kind then return end
  wire.modern[sender], wire.waiting[sender], wire.asked[sender] = true, nil, nil
  if kind == "H" then
    if msg == "H\t" .. summary() then enqueue("E", sender, 0) else sendList(sender) end
  elseif kind == "L" then
    onList(sender, msg)
  elseif kind == "G" then
    onWanted(sender, msg)
  end
  return true
end

sync = function()
  local text = "H\t" .. summary()
  for name in pairs(LIDERLER) do
    if name ~= me() then enqueue(text, name, 0) end
  end
end
end

C_Timer.NewTicker(1.1, function()
  if not queue[1] then return end
  if IsInGuild() and GetNumGuildMembers() == 0 then return end   -- guild listesi henuz gelmedi
  -- cevrimdisi olanlarin mesajlarini tek seferde at: giris yapinca gecmisi kendileri ister
  local known = {}
  while queue[1] do
    local name = queue[1][2]
    if known[name] == nil then known[name] = target(name) or false end
    if known[name] then break end
    dequeue()
  end
  local m = queue[1]
  if not m then return end
  local to = known[m[2]]
  local r = C_ChatInfo.SendAddonMessage(PREFIX, m[1], "WHISPER", to)
  if r == true or r == 0 then
    if m[1]:sub(1, 2) == "H\t" then wire.waiting[m[2]] = GetTime() end
    dequeue()
  end
end)

C_Timer.NewTicker(15, function()
  if IsInGuild() then C_GuildInfo.GuildRoster() end
  if IsInGuild() and not gate.enchanters then gate.scan() end
  -- ozete yanit gelmedi: eski surum olabilir (ya da addon'u yok)
  for name, at in pairs(wire.waiting) do
    if GetTime() - at > 20 then
      wire.waiting[name] = nil
      if not wire.modern[name] then
        wire.asked[name] = true
        enqueue("Q", name, 0)
      end
    end
  end
end)

-- loot'u yoneten: raidde yalnizca raid lideri (parti ve tek basina testte herkes)
local function inCharge()
  return demo ~= nil or not IsInRaid() or UnitIsGroupLeader("player")
end

local function onLoot(msg, player)
  if issecretvalue and (issecretvalue(msg) or issecretvalue(player)) then return end
  -- sadece kayit aciksa, raid grubunda ve raid instance icindeyken
  if not player or player == "" then return end
  if not testMode and not demo and (not IsInRaid() or select(2, IsInInstance()) ~= "raid") then return end
  local link = msg:match("(|c.-|Hitem:.-|h|r)")
  if not link then return end
  local quality = demo and 4 or C_Item.GetItemQualityByID(link)
  local id, name = tonumber(link:match("item:(%d+)")), link:match("%[(.-)%]")
  local onList = pooled(id) or srActive() and (srList().items[id] or srList().hard[id])
  if not onList and (quality or 0) < (testMode and 2 or MIN_KALITE) then return end
  player = identity(player)
  local losers = dropTaken(id, player)
  local passed = given[id]
  if passed and passed[2] == "DE" and passed[1] == nameKey(player) and GetTime() - passed[3] < 120 then gate.tellMats(link, id, player) end
  local state = gate.state()
  if state == false or ignored(id, name) then return end
  -- "Ver" ile verildiyse asama kesin ; yoksa once reserve, sonra son 10 dakikadaki MS duyurusu
  -- OS'de sorulur: item oyunun menusunden DE icin verilmis olabilir
  local gave, stage, tag = given[id], lastStage[id], nil
  if gave and gave[1] == nameKey(player) and GetTime() - gave[3] < 120 then
    tag, given[id] = gave[2], nil
  elseif stage and stage[1] == "DE" and GetTime() - stage[2] < 600 then
    tag = "DE"
  elseif reserved(player, id) then
    tag = "SR"
  elseif stage and stage[1] == "MS" and GetTime() - stage[2] < 600 then
    tag = "MS"
  end
  lastStage[id] = nil   -- sonraki kopya kendi duyurusunu bekler
  local t, raid, lead = GetServerTime(), raidName(), leader()
  local function save()
    if tag == "DE" then bury(t, id, player, name, raid, lead) return end
    local e = create(t, id, player, name, 0, raid, lead, tag)
    if losers and not e.s then
      e.s = losers
      change(e)
    end
    if DefterdarAyar.sor and inCharge() and (e.k or "-") == "-" and e.d == 0 then ask(e) end
  end
  if state == nil then   -- henuz cevap verilmedi: item bekletilir, yeniden sorulur
    gate.held[#gate.held + 1] = { save = save, key = gate.key() }
    gate.check()
  else
    save()
  end
end

local function onSync(msg, channel, sender)
  if demo then return end   -- demo kapaninca yeniden istenir
  if issecretvalue and (issecretvalue(msg) or issecretvalue(sender)) then return end
  sender = shortName(sender)
  if channel ~= "WHISPER" or not LIDERLER[sender] or sender == me() then return end
  if blocked(sender) then return end
  heard[sender] = GetTime()
  DefterdarAyar.son[sender] = GetServerTime()
  if wire.receive(sender, msg) then return end
  if msg == "P" then   -- eski surumun "buradayim" yaniti
    if wire.asked[sender] then
      wire.asked[sender] = nil
      sendHistory(sender)
    end
    return
  end
  if msg == "Q" then
    enqueue("P", sender, 0)
    if GetTime() - (lastRequest[sender] or -999) > 60 then
      lastRequest[sender] = GetTime()
      sendHistory(sender)
    end
    return
  end
  if msg:sub(1, 2) == "S\t" then receiveLosers(sender, msg) return end
  local r = decode(msg, "\t")
  if not r then return end
  if r.m == 0 and ignored(r.i, r.n) and not find(r) then return end
  merge(r)
end

-- ---------- Pencere ----------
-- ---------- Temalar (renkleri buradan degistir) ----------
-- alt: varsa renk yukaridan asagi buna dogru gecer
-- uzeri: fare butonun ustundeyken ; cerceve: buton kenari ; kalin: pencere kenari
local TEMALAR = {
  klasik = {
    zemin = { 0.115, 0.09, 0.07, 0.97, alt = { 0.07, 0.055, 0.043, 0.97 } },
    baslik = { 0.23, 0.17, 0.10, 1, alt = { 0.14, 0.10, 0.06, 1 } },
    kutu = { 0.04, 0.03, 0.024, 1 }, cizgi = { 0.36, 0.28, 0.16, 1 }, kenar = { 0.55, 0.43, 0.24, 1 }, kalin = 2,
    vurgu = { 1, 0.82, 0, 1 }, serit = { 0.65, 0.51, 0.25, 1 },
    buton = { 0.29, 0.21, 0.125, 1, alt = { 0.17, 0.12, 0.07, 1 } }, cerceve = { 0.50, 0.40, 0.23, 1 },
    uzeri = { 0.45, 0.33, 0.17, 1, alt = { 0.30, 0.21, 0.11, 1 } },
    sil = { 0.50, 0.14, 0.10, 1, alt = { 0.30, 0.07, 0.05, 1 } },
    silUzeri = { 0.68, 0.20, 0.14, 1, alt = { 0.45, 0.11, 0.08, 1 } },
    soluk = { 0.73, 0.65, 0.49 }, satir = { 1, 0.82, 0 }, parla = { 1, 0.82, 0, 0.16 },
    carpi = { 1, 0.82, 0, 1 }, butonYazi = "GameFontNormalSmall", baslikYazi = "GameFontNormal",
    hexVurgu = "|cffffd100", hexSoluk = "|cffb9a57c", hexAlt = "|cffe8dcc0",
  },
  modern = {
    zemin = { 0.06, 0.07, 0.09, 0.97 }, baslik = { 0.10, 0.11, 0.15, 1 },
    kutu = { 0.12, 0.13, 0.17, 1 }, cizgi = { 0.22, 0.24, 0.30, 1 }, kenar = { 0.22, 0.24, 0.30, 1 }, kalin = 1,
    vurgu = { 0.30, 0.56, 0.96, 1 }, serit = { 0.30, 0.56, 0.96, 1 },
    buton = { 0.17, 0.19, 0.25, 1 }, uzeri = { 0.30, 0.56, 0.96, 1 },
    sil = { 0.45, 0.16, 0.18, 1 }, silUzeri = { 0.70, 0.22, 0.24, 1 },
    soluk = { 0.60, 0.64, 0.72 }, satir = { 1, 1, 1 }, parla = { 0.30, 0.56, 0.96, 0.22 },
    carpi = { 0.85, 0.88, 0.94, 1 }, butonYazi = "GameFontHighlightSmall", baslikYazi = "GameFontHighlight",
    hexVurgu = "|cff4d8ff5", hexSoluk = "|cff99a3b8", hexAlt = "|cff4d8ff5",
  },
}
local RENK = TEMALAR.klasik

local function paint(t, color)
  if color.alt and t.SetGradient and CreateColor then
    t:SetColorTexture(1, 1, 1, 1)
    t:SetGradient("VERTICAL", CreateColor(unpack(color.alt)), CreateColor(unpack(color)))
  else
    t:SetColorTexture(unpack(color))
  end
end

local function fill(parent, color, layer)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  paint(t, color)
  t:SetAllPoints()
  return t
end

-- ana listenin ustune acilabilen her sey: fare bunlardayken alttaki satir parlamaz
local overlays = {}

local function covered()
  for _, f in ipairs(overlays) do
    if f:IsVisible() and f:IsMouseOver() then return true end
  end
end

local function border(parent, color, size)
  local sides = { { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
    { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }
  for k, side in ipairs(sides) do
    local t = parent:CreateTexture(nil, "BORDER")
    t:SetColorTexture(unpack(color))
    t:SetPoint(side[1])
    t:SetPoint(side[2])
    if k < 3 then t:SetHeight(size or 1) else t:SetWidth(size or 1) end
  end
end

local function label(parent, font, text, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  fs:SetText(T(text))
  if color then fs:SetTextColor(unpack(color)) end
  return fs
end

local function button(parent, text, w, x, y, onClick, color, hover)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 20)
  b:SetPoint("TOPLEFT", x, y - 1)
  local bg = fill(b, color or RENK.buton)
  -- baslik cubugundaki X ve disli cercevesiz
  if RENK.cerceve and color ~= RENK.baslik then border(b, RENK.cerceve) end
  local fs = label(b, RENK.butonYazi, "")
  fs:SetPoint("CENTER")
  b:SetFontString(fs)
  b:SetText(T(text))
  b:SetScript("OnEnter", function() paint(bg, hover or RENK.uzeri) end)
  b:SetScript("OnLeave", function() paint(bg, color or RENK.buton) end)
  b:SetScript("OnClick", onClick)
  return b
end

-- cizilmis carpi: kapatma ve listeden cikarma butonlari
local function cross(b, size)
  local t = b:CreateTexture(nil, "ARTWORK")
  t:SetTexture("Interface\\AddOns\\Defterdar\\close")
  t:SetSize(size, size)
  t:SetPoint("CENTER")
  t:SetVertexColor(unpack(RENK.carpi))
end

local function input(parent, text, w, x, y)
  label(parent, "GameFontNormalSmall", text, RENK.soluk):SetPoint("TOPLEFT", x, y)
  local box = CreateFrame("EditBox", nil, parent)
  box:SetSize(w, 24)
  box:SetPoint("TOPLEFT", x, y - 15)
  box:SetFontObject("GameFontHighlight")
  box:SetTextInsets(8, 8, 0, 0)
  box:SetAutoFocus(false)
  fill(box, RENK.kutu)
  border(box, RENK.cizgi)
  box:SetScript("OnEscapePressed", box.ClearFocus)
  return box
end

-- duz pencere: zemin, kenarlik, baslik cubugu, kapatma tusu
local function panel(frame, text)
  if frame ~= win then overlays[#overlays + 1] = frame end
  fill(frame, RENK.zemin)
  border(frame, RENK.kenar, RENK.kalin)
  local edge = RENK.kalin
  local bar = frame:CreateTexture(nil, "BORDER")
  paint(bar, RENK.baslik)
  bar:SetPoint("TOPLEFT", edge, -edge)
  bar:SetPoint("TOPRIGHT", -edge, -edge)
  bar:SetHeight(30 - edge)
  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(unpack(RENK.serit))
  line:SetPoint("TOPLEFT", edge, -30)
  line:SetPoint("TOPRIGHT", -edge, -30)
  line:SetHeight(2)
  frame.title = label(frame, RENK.baslikYazi, text)
  frame.title:SetPoint("TOPLEFT", 14, -9)
  local close = button(frame, "", 24, 0, 0, function()
    frame:Hide()
    if frame.onClose then frame.onClose() end
  end, RENK.baslik, RENK.sil)
  close:SetHeight(22)
  cross(close, 13)
  close:ClearAllPoints()
  close:SetPoint("TOPRIGHT", -5, -4)
end

local function showItem(owner, e)
  if not e then return end
  -- ID'si olmayan kayit: oyun item'i taniyorsa isimden bul
  local link = e.i > 0 and ("item:" .. e.i) or select(2, C_Item.GetItemInfo(e.n))
  if not link then return end
  GameTooltip:SetOwner(owner, "ANCHOR_CURSOR")
  GameTooltip:SetHyperlink(link)
  GameTooltip:Show()
end

-- "gg.aa.yyyy" -> yyyyaagg sayisi; bos = nil, hatali = false
local function day8(box)
  local text = strtrim(box:GetText())
  if text == "" then return nil end
  local d, m, y = text:match("^(%d%d?)%.(%d%d?)%.(%d%d%d%d)$")
  if not d then return false end
  return tonumber(y) * 10000 + tonumber(m) * 100 + tonumber(d)
end

-- ---------- Acilir takvim ----------
local AYLAR = { "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
  "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık" }

local function makeCalendar(parent)
  local cal = CreateFrame("Frame", nil, parent)
  cal:SetSize(206, 198)
  cal:SetFrameStrata("TOOLTIP")
  cal:EnableMouse(true)
  fill(cal, RENK.zemin)
  border(cal, RENK.serit)
  overlays[#overlays + 1] = cal
  cal:Hide()
  local year, month, days = 2026, 1, {}
  local title = label(cal, "GameFontNormal", "")
  title:SetPoint("TOP", 0, -10)

  local function draw()
    title:SetText(T(AYLAR[month]) .. " " .. year)
    local first = (tonumber(date("%w", time({ year = year, month = month, day = 1, hour = 12 }))) + 6) % 7
    local count = tonumber(date("%d", time({ year = year, month = month + 1, day = 0, hour = 12 })))
    for k, b in ipairs(days) do
      local d = k - first
      b.day = (d >= 1 and d <= count) and d or nil
      b:SetShown(b.day ~= nil)
      b:SetText(b.day and tostring(b.day) or "")
    end
  end

  local function move(step)
    month = month + step
    if month < 1 then month, year = 12, year - 1 elseif month > 12 then month, year = 1, year + 1 end
    draw()
  end
  button(cal, "<", 26, 6, -5, function() move(-1) end)
  button(cal, ">", 26, 174, -5, function() move(1) end)

  for c, name in ipairs({ "Pt", "Sa", "Ça", "Pe", "Cu", "Ct", "Pz" }) do
    label(cal, "GameFontNormalSmall", name, RENK.soluk):SetPoint("TOP", cal, "TOPLEFT", 19 + (c - 1) * 28, -32)
  end
  for k = 1, 42 do
    local x, y = 6 + ((k - 1) % 7) * 28, -46 - math.floor((k - 1) / 7) * 25
    days[k] = button(cal, "", 26, x, y, function(self)
      cal.box:SetText(string.format("%02d.%02d.%04d", self.day, month, year))
      cal:Hide()
      if cal.pick then cal.pick() end
    end)
  end

  -- kutunun bulundugu pencere kapaninca takvim de kapansin
  cal:SetScript("OnUpdate", function(self)
    if self.box and not self.box:IsVisible() then self:Hide() end
  end)

  -- tarih kutusuna tiklayinca takvim acilir, elle yazmak da mumkun
  return function(box, pick)
    box:SetScript("OnMouseDown", function(self)
      if not self:IsEnabled() then return end
      if cal:IsShown() and cal.box == self then cal:Hide() return end
      local d, m, y = self:GetText():match("^(%d+)%.(%d+)%.(%d%d%d%d)$")
      month = tonumber(m) or tonumber(date("%m"))
      year = tonumber(y) or tonumber(date("%Y"))
      if month < 1 or month > 12 then month = tonumber(date("%m")) end
      cal.box, cal.pick = self, pick
      cal:ClearAllPoints()
      cal:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
      draw()
      cal:Show()
    end)
  end
end

local linkBoxes = {}   -- shift+tik ile item linki alabilen kutular

local function popup(parent, name, w, h, title)
  local f = CreateFrame("Frame", name, parent)
  f:SetSize(w, h)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:EnableMouse(true)
  panel(f, title)
  f:Hide()
  return f
end

local function colored(e)
  local quality = e.i > 0 and C_Item.GetItemQualityByID(e.i)
  local color = quality and ITEM_QUALITY_COLORS[quality]
  local name = "[" .. e.n .. "]"
  if color then name = color.hex .. name .. "|r" end
  return name
end

-- ---------- Hizli tur secimi (loot dusunce) ----------
local askFrame
local askList = {}

local function buildAsk()
  local f = CreateFrame("Frame", "DefterdarAsk", UIParent)
  f:SetSize(14 + (#TURLER + 1) * 77 + 7, 118)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  local at = DefterdarAyar.sorYer
  if at then f:SetPoint(at[1], UIParent, at[2], at[3], at[4]) else f:SetPoint("TOP", 0, -170) end
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relative, x, y = self:GetPoint()
    DefterdarAyar.sorYer = { point, relative, x, y }
  end)
  panel(f, "Tür seç")
  -- X ile kapatinca bekleyenler atlanir; kayitlar listede "-" olarak kalir
  f:SetScript("OnHide", function(self) if not self:IsShown() then wipe(askList) end end)
  f.who = label(f, "GameFontHighlight", "")
  f.who:SetPoint("TOPLEFT", 14, -42)
  f.what = label(f, "GameFontHighlight", "")
  f.what:SetPoint("TOPLEFT", 14, -60)
  f.what:SetWidth(#TURLER * 77 + 70)
  f.what:SetJustifyH("LEFT")
  f.what:SetWordWrap(false)
  local hover = CreateFrame("Frame", nil, f)
  hover:SetAllPoints(f.what)
  hover:EnableMouse(true)
  hover:SetScript("OnEnter", function(self) showItem(self, f.e) end)
  hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
  for k, tag in ipairs(TURLER) do
    button(f, tag, 70, 14 + (k - 1) * 77, -86, function()
      f.e.k = tag
      if tag == "DE" then f.e.d = 1 end   -- DE kaydedilmez
      change(f.e)
    end)
  end
  button(f, "Sonra", 70, 14 + #TURLER * 77, -86, function()
    table.remove(askList, 1)
    drawAsk()
  end, RENK.kutu)
  return f
end

-- turu secilen ya da silinen kayitlar siradan duser
drawAsk = function()
  for k = #askList, 1, -1 do
    if (askList[k].k or "-") ~= "-" or askList[k].d == 1 then table.remove(askList, k) end
  end
  local e = askList[1]
  if not e then
    if askFrame then askFrame:Hide() end
    return
  end
  askFrame = askFrame or buildAsk()
  askFrame.e = e
  askFrame.title:SetText(T("Tür seç") .. (#askList > 1 and " (" .. #askList .. ")" or ""))
  askFrame.who:SetText(painted(e.p))
  askFrame.what:SetText(colored(e))
  askFrame:Show()
end

ask = function(e)
  if not tContains(askList, e) then askList[#askList + 1] = e end
  drawAsk()
end

-- ---------- Senkron durumu ----------
local function ago(t)
  local m = math.floor((GetServerTime() - t) / 60)
  if m < 1 then return T("az önce") end
  if m < 60 then return string.format(T("%d dk önce"), m) end
  if m < 1440 then return string.format(T("%d saat önce"), math.floor(m / 60)) end
  return string.format(T("%d gün önce"), math.floor(m / 1440))
end

-- her officer icin: ad, durum yazisi, cevrimici, guild'de var
local function syncState()
  local out = {}
  local ready = GetNumGuildMembers() > 0
  for name in pairs(LIDERLER) do
    if name ~= me() then
      local full, online = member(name)
      local last = DefterdarAyar.son[name]
      local text
      if not full then
        text = ready and "|cffff5555" .. T("guild'de bulunamadı") .. "|r" or "..."
      elseif blocked(name) then
        online = false
        text = "|cffff5555" .. T("rütbesi yetersiz") .. "|r"
      else
        text = (online and "|cff55dd55" .. T("çevrimiçi") or RENK.hexSoluk .. T("çevrimdışı")) .. "|r, " ..
          (last and T("son yanıt: ") .. ago(last) or T("henüz yanıt yok"))
      end
      out[#out + 1] = { name = name, text = text, online = online, missing = ready and not full }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function syncTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(T("Senkron"))
  local all = syncState()
  for _, one in ipairs(all) do GameTooltip:AddDoubleLine(one.name, one.text, 1, 1, 1, 0.8, 0.8, 0.8) end
  if #all == 0 then GameTooltip:AddLine(T("Ayarlar'dan officer ekle"), 1, 1, 1) end
  GameTooltip:AddLine(string.format(T("Kuyrukta bekleyen: %d"), #queue), 0.6, 0.64, 0.72)
  GameTooltip:Show()
end

-- ---------- Oyuncu ozeti ----------
local function makeSummary(parent)
  local f = popup(parent, "DefterdarSummary", 520, 372, "")
  local total = label(f, "GameFontHighlight", "")
  total:SetPoint("TOPLEFT", 16, -44)
  local last = label(f, "GameFontNormalSmall", "", RENK.soluk)
  last:SetPoint("TOPLEFT", 16, -66)
  local lines, list, offset = {}, {}, 0

  local function draw()
    offset = math.max(0, math.min(offset, #list - #lines))
    for k, line in ipairs(lines) do
      local e = list[k + offset]
      line.e = e
      line:SetShown(e ~= nil)
      if e then
        line.date:SetText(date("%d.%m.%Y", e.t))
        line.item:SetText(colored(e))
        line.tag:SetText(e.k or "-")
        line.raid:SetText(e.r or "-")
      end
    end
  end

  for k = 1, 12 do
    local line = CreateFrame("Frame", nil, f)
    line:SetSize(496, 22)
    line:SetPoint("TOPLEFT", 12, -88 - (k - 1) * 22)
    line:EnableMouse(true)
    fill(line, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
    for _, c in ipairs({ { "date", 6, 76 }, { "item", 88, 220 }, { "tag", 314, 30 }, { "raid", 350, 142 } }) do
      local fs = label(line, "GameFontHighlightSmall", "")
      fs:SetPoint("LEFT", c[2], 0)
      fs:SetWidth(c[3])
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
      line[c[1]] = fs
    end
    line:SetScript("OnEnter", function(self) showItem(self, self.e) end)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    lines[k] = line
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 draw() end)

  return function(name)
    list, offset = {}, 0
    local count = { SR = 0, MS = 0, OS = 0, DE = 0 }
    for _, e in ipairs(book()) do
      if e.d == 0 and e.k ~= "LP" and e.p == name then
        list[#list + 1] = e
        if count[e.k] then count[e.k] = count[e.k] + 1 end
      end
    end
    table.sort(list, function(a, b) return a.t > b.t end)
    f.title:SetText(painted(name))
    total:SetText(T("Toplam") .. " " .. #list .. " item   |   SR " .. count.SR .. "   MS " .. count.MS .. "   OS " .. count.OS .. "   DE " .. count.DE ..
      "   " .. T("Etiketsiz") .. " " .. (#list - count.SR - count.MS - count.OS - count.DE))
    local points = lootPoints()[nameKey(name)]
    last:SetText(string.format(T("Loot Puanı: %d"), points and points.points or 0) .. (list[1] and "   |   " or "") .. (list[1] and (T("Son loot: ") .. date("%d.%m.%Y %H:%M", list[1].t)) or ""))
    draw()
    f:Show()
  end
end

local function pasteBox(f)
  local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 14, -74)
  scroll:SetPoint("BOTTOMRIGHT", -34, 14)
  fill(scroll, RENK.kutu)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetMaxLetters(0)
  box:SetSize(570, 310)
  box:SetFontObject("GameFontHighlightSmall")
  box:SetAutoFocus(false)
  box:SetScript("OnEscapePressed", function() f:Hide() end)
  scroll:SetScrollChild(box)
  -- bos kutu tek satir yuksekliginde kalir: alanin her yerine tiklayinca imlec gelsin
  scroll:EnableMouse(true)
  scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
  return box
end

-- ---------- SR listesi penceresi ----------
local srWindow

local function openSR()
  if srWindow then srWindow() return end
  local f = popup(UIParent, "DefterdarSoftRes", 620, 400, "Soft Reserve Import")
  local status = label(f, "GameFontNormalSmall", "", RENK.soluk)
  status:SetPoint("TOPRIGHT", -14, -46)
  local box = pasteBox(f)

  local function describe()
    if not srList() then return T("softres.it > Gargul Export metnini Ctrl+V ile yapıştır") end
    if not srActive() then return "|cffffaa33" .. T("Liste 24 saati geçti, yenisini yapıştır") .. "|r" end
    local text = string.format(T("%d oyuncu, %d reserve - %s"), srList().players, srList().count, date("%d.%m.%Y %H:%M", srList().t))
    -- isimler oyundakiyle tutuyor mu
    if IsInRaid() then
      local group, matched = groupNames(), 0
      for _, name in ipairs(group) do
        if srKey(name, group) then matched = matched + 1 end
      end
      text = text .. string.format(T("  |  gruptaki %d kişiden %d eşleşti"), #group, matched)
    end
    return text
  end

  button(f, "Listeyi aktar", 100, 14, -40, function()
    if importSR(box:GetText()) then
      box:SetText("")
      status:SetText("|cff55dd55" .. describe() .. "|r")
      if refresh then refresh() end
    else
      status:SetText("|cffff5555" .. T("Liste okunamadı: Gargul ya da CSV metnini aynen yapıştır") .. "|r")
    end
  end)
  button(f, "Listeyi sil", 80, 120, -40, function()
    if demo then demo.sr = nil else DefterdarKarakter.sr = nil end
    status:SetText(describe())
    if refresh then refresh() end
  end, RENK.buton, RENK.sil)

  srWindow = function()
    box:SetText("")
    status:SetText(describe())
    f:Show()
    box:SetFocus()
  end
  srWindow()
end

-- ---------- Kura listesi ----------
-- Kura sitesinden yapistirilan isimler: online mi, grupta mi, davet et, fisilda.
-- Hicbir davet kendiliginden gitmez, her biri bir tiklamadir.
local kuraFrame, openKura
do
  local BEKLE = 70               -- cevapsiz davet bu kadar saniye sonra "cevap yok" sayilir
  local davet, soru = {}, {}     -- anahtar -> { s, t } ; anahtar -> { on, t } (/who ya da oyunun cevabi)
  local asking                   -- cevabi beklenen /who: { key, t }
  local note, noteAt = nil, 0
  local draw

  -- buyuk/kucuk harf farki sayilmaz, É gibi harfler dahil
  local function keyOf(name)
    return (nameKey(name):gsub("\195([\128-\150\152-\158])", function(c) return "\195" .. string.char(c:byte() + 32) end))
  end

  local function hidden(...)
    if not issecretvalue then return false end
    for k = 1, select("#", ...) do
      if issecretvalue((select(k, ...))) then return true end
    end
    return false
  end

  -- alan "Ad Soyad" ya da "Ad-Soyad" ise "Ad Soyad"
  local function fullName(field)
    field = strtrim(field):gsub("^[#%*%-%.]+%s*", ""):gsub("^%d+%s*[%.%)%-]*%s*", ""):gsub("%s+%d+$", "")
    local first, last = field:match("^([%a\128-\255]+)[%s%-]([%a\128-\255]+)$")
    if first then return first .. " " .. last end
  end

  -- metindeki isimler ve okunamayan satirlar
  local function parse(text)
    local names, bad, seen = {}, {}, {}
    text = text:gsub("\r", "\n"):gsub("\194\160", " ")            -- bolunmez bosluk
      :gsub("\226\128[\147\148]", " - ")                            -- uzun tireler
      :gsub("[\226-\239][\128-\191][\128-\191]", " ")              -- madde imi, tik, gorunmez karakter
      :gsub("[\240-\247][\128-\191]+", " ")                        -- emoji
    for line in text:gmatch("[^\n]+") do
      local found = false
      -- virgul, ; ve | birden cok ismi ayirabilir
      for part in line:gsub("%b()", " "):gsub("%b[]", " "):gmatch("[^,;|]+") do
        -- sekme, " - " ve : ismin yanindaki bilgiyi (class, puan) ayirir: ilk isim alinir
        for field in part:gsub("%s+%-%s+", "\t"):gsub(":", "\t"):gmatch("[^\t]+") do
          local name = fullName((field:gsub("%s+", " ")))
          if name then
            found = true
            if not seen[keyOf(name)] then
              seen[keyOf(name)] = true
              names[#names + 1] = name
            end
            break
          end
        end
      end
      if not found and line:find("[%a\128-\255]") then bad[#bad + 1] = strtrim(line) end
    end
    return names, bad
  end

  -- anahtar -> { ad, online, grupta }: grup ve guild'den bilinenler, oyundaki yazimlariyla
  local function known()
    local out = {}
    for k = 1, GetNumGuildMembers() do
      local full, _, _, _, _, _, _, _, online = GetGuildRosterInfo(k)
      if full and not hidden(full, online) then
        local name = shortName(full)
        out[keyOf(name)] = { name = name, on = online and true or false }
      end
    end
    local function add(unit)
      local name = unitName(unit)
      if not name then return end
      local on = UnitIsConnected(unit)
      out[keyOf(name)] = { name = name, on = hidden(on) or on and true or false, group = true }
    end
    local raid = IsInRaid()
    for k = 1, GetNumGroupMembers() - (raid and 0 or 1) do add((raid and "raid" or "party") .. k) end
    add("player")
    return out
  end

  -- online mi: true, false ya da nil (bilinmiyor) ; ikinci deger: sorularak ogrenildiyse saati
  local function presence(name, one)
    if one then return one.on end
    local friend = C_FriendList.GetFriendInfo(name) or C_FriendList.GetFriendInfo(whisperName(name))
    if friend and not hidden(friend.connected) then return friend.connected and true or false end
    local asked = soru[keyOf(name)]
    if asked then return asked.on, asked.t end
  end

  local function tell(text)
    note, noteAt = text, GetTime()
    if draw then draw() end
  end

  -- guild'de ve arkadas listesinde olmayanlar icin /who ; oyun yalnizca tiklamayla izin verir
  local function askWho(name)
    if asking and GetTime() - asking.t < 5 then return tell(T("Önceki sorgunun cevabı bekleniyor")) end
    asking = { key = keyOf(name), t = GetTime() }
    local mine = asking
    C_FriendList.SetWhoToUi(true)   -- sonuc sohbete yazilmasin
    C_FriendList.SendWho((WHO_TAG_EXACT or "x-") .. whisperName(name), Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Item)
    C_Timer.After(5, function()
      if asking ~= mine then return end
      asking = nil
      C_FriendList.SetWhoToUi(false)
      tell(T("Cevap gelmedi, birkaç saniye sonra tekrar dene"))
    end)
    tell(string.format(T("Soruluyor: %s"), name))
  end

  local function onWho()
    if not asking then return end
    local on = false
    for k = 1, (C_FriendList.GetNumWhoResults()) do
      local info = C_FriendList.GetWhoInfo(k)
      if info and not hidden(info.fullName) and keyOf(shortName(info.fullName)) == asking.key then on = true end
    end
    soru[asking.key] = { on = on, t = GetServerTime() }
    asking, note = nil, nil
    C_FriendList.SetWhoToUi(false)
    draw()
  end

  local function invite(name)
    if IsInGroup() and not UnitIsGroupLeader("player") and not (IsInRaid() and UnitIsGroupAssistant("player")) then
      return tell(T(IsInRaid() and "Davet için raid lideri ya da assistant olmalısın" or "Davet için parti lideri olmalısın"))
    end
    if not IsInGroup() then print(T("Defterdar: yeni grup kurulunca loot Group Loot'a döner, Master Loot'u yeniden seç")) end
    davet[keyOf(name)] = { s = "gitti", t = GetTime() }
    C_PartyInfo.InviteUnit(name)
    draw()
  end

  local function whisper(name)
    local send = ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell
    send(whisperName(name))
  end

  local function pattern(global, english)
    local text = type(global) == "string" and global:find("%s", 1, true) and global or english
    return "^" .. text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"
  end
  local CEVAP = {
    { pattern(ERR_BAD_PLAYER_NAME_S, "Cannot find player '%s'."), nil, false },
    { pattern(ERR_CHAT_PLAYER_NOT_FOUND_S, "No player named '%s' is currently playing."), nil, false },
    { pattern(ERR_DECLINE_GROUP_S, "%s declines your group invitation."), "red", true },
    { pattern(ERR_ALREADY_IN_GROUP_S, "%s is already in a group."), "baska", true },
  }
  local function onReply(text)
    if hidden(text) or type(text) ~= "string" then return end
    for _, c in ipairs(CEVAP) do
      local name = text:match(c[1])
      if name then
        local key = keyOf(shortName(name))
        soru[key] = { on = c[3], t = GetServerTime() }
        if davet[key] then davet[key] = c[2] and { s = c[2], t = GetTime() } or nil end
        draw()
        return
      end
    end
  end

  local DAVET = { gitti = "|cffffd100Davet gitti|r", red = "|cffff5555Reddetti|r",
    baska = "|cffffaa33Başka grupta|r", cevapsiz = "|cffffaa33Cevap yok|r" }

  local function build()
    local f = popup(UIParent, "DefterdarKuraFrame", 640, 470, "Parti Davet")
    kuraFrame = f
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if not tContains(UISpecialFrames, "DefterdarKuraFrame") then tinsert(UISpecialFrames, "DefterdarKuraFrame") end
    local info = label(f, "GameFontNormalSmall", "", RENK.soluk)
    info:SetPoint("TOPRIGHT", -14, -46)
    local foot = label(f, "GameFontNormalSmall", "", RENK.soluk)
    foot:SetPoint("BOTTOMLEFT", 14, 12)
    local rows, offset = {}, 0

    local paste = popup(f, "DefterdarKuraPaste", 440, 380, "Kura listesini yapıştır")
    local problem = label(paste, "GameFontNormalSmall", "", RENK.soluk)
    problem:SetPoint("TOPRIGHT", -14, -46)
    local box = pasteBox(paste)
    box:SetSize(390, 290)
    button(paste, "Listeyi oku", 100, 14, -40, function()
      local names, bad = parse(box:GetText())
      if #names == 0 then problem:SetText("|cffff5555" .. T("\"Ad Soyad\" bulunamadı") .. "|r") return end
      DefterdarKura = names
      wipe(davet)
      offset, note = 0, nil
      for k = 1, math.min(#bad, 10) do
        print(string.format(T("Defterdar: okunamayan satır: %s"), (bad[k]:sub(1, 80):gsub("|", "||"))))
      end
      paste:Hide()
      draw()
    end)
    local function openPaste()
      box:SetText("")
      problem:SetText(T("Siteden kopyala, Ctrl+V ile yapıştır"))
      paste:Show()
      box:SetFocus()
    end
    button(f, "Liste yapıştır", 110, 14, -40, openPaste)
    button(f, "Listeyi sil", 80, 130, -40, function()
      DefterdarKura = nil
      wipe(davet)
      draw()
    end, RENK.buton, RENK.sil)

    for k, head in ipairs({ { "Karakter", 20 }, { "Durum", 204 }, { "Davet", 318 } }) do
      label(f, "GameFontNormalSmall", head[1], RENK.soluk):SetPoint("TOPLEFT", head[2], -72)
    end
    for k = 1, 15 do
      local row = CreateFrame("Frame", nil, f)
      row:SetSize(616, 23)
      row:SetPoint("TOPLEFT", 12, -88 - (k - 1) * 23)
      fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
      row.who = label(row, "GameFontHighlight", "")
      row.who:SetPoint("LEFT", 8, 0)
      row.who:SetWidth(178)
      row.who:SetJustifyH("LEFT")
      row.who:SetWordWrap(false)
      row.on = label(row, "GameFontHighlightSmall", "")
      row.on:SetPoint("LEFT", 192, 0)
      row.state = label(row, "GameFontHighlightSmall", "")
      row.state:SetPoint("LEFT", 306, 0)
      -- guild ve arkadas disindakiler: tiklayinca /who ile sorulur
      row.ask = button(row, "Sorgula", 60, 192, -1, function() askWho(row.name) end)
      row.again = CreateFrame("Button", nil, row)
      row.again:SetPoint("LEFT", 192, 0)
      row.again:SetSize(108, 20)
      row.again:SetScript("OnClick", function() askWho(row.name) end)
      row.again:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T("O saatteki durum. Yeniden sormak için tıkla"))
        GameTooltip:Show()
      end)
      row.again:SetScript("OnLeave", function() GameTooltip:Hide() end)
      row.invite = button(row, "Davet et", 76, 412, -1, function() invite(row.name) end)
      row.tell = button(row, "Fısılda", 70, 494, -1, function() whisper(row.name) end)
      cross(button(row, "", 22, 586, -1, function()
        for i, name in ipairs(DefterdarKura or {}) do
          if name == row.raw then table.remove(DefterdarKura, i) break end
        end
        draw()
      end, RENK.buton, RENK.sil), 9)
      rows[k] = row
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 draw() end)

    draw = function()
      if not f:IsShown() then return end
      local names, people, mine = DefterdarKura or {}, known(), keyOf(me())
      local online, joined = 0, 0
      offset = math.max(0, math.min(offset, #names - #rows))
      for k, raw in ipairs(names) do
        local key = keyOf(raw)
        local one = people[key]
        local on, when = presence(raw, one)
        if on then online = online + 1 end
        if one and one.group then
          joined = joined + 1
          davet[key] = nil
        end
        local row = rows[k - offset]
        if row then
          local d = davet[key]
          if d and d.s == "gitti" and GetTime() - d.t > BEKLE then d.s = "cevapsiz" end
          row.raw, row.name = raw, one and one.name or raw
          row.who:SetText(k .. ". " .. painted(row.name))
          row.on:SetText(on == nil and "" or (on and "|cff55dd55" or "|cff999999") .. T(on and "Online" or "Offline") .. "|r"
            .. (when and RENK.hexSoluk .. " " .. date("%H:%M", when) .. "|r" or ""))
          row.ask:SetShown(on == nil)
          row.again:SetShown(when ~= nil)
          row.state:SetText(one and one.group and "|cff55dd55" .. T("Grupta") .. "|r" or d and T(DAVET[d.s]) or "")
          row.invite:SetShown(not (one and one.group))
          row.tell:SetShown(key ~= mine)
        end
      end
      for k, row in ipairs(rows) do row:SetShown(names[k + offset] ~= nil) end
      info:SetText(string.format(T("%d kişi   |   online %d   |   grupta %d"), #names, online, joined))
      if note and GetTime() - noteAt > 8 then note = nil end
      foot:SetText(note or #names == 0 and T("Liste boş: kura sitesinden kopyalayıp Liste yapıştır'a bas")
        or #names > #rows and string.format("%d-%d / %d", offset + 1, math.min(offset + #rows, #names), #names) or "")
    end

    f:SetScript("OnShow", function()
      if IsInGuild() then C_GuildInfo.GuildRoster() end
      draw()
    end)
    f.openPaste = openPaste
  end

  openKura = function()
    if demo then print(T("Defterdar: demo açıkken Parti Davet açılmaz, önce demoyu kapat")) return end
    if not kuraFrame then build() end
    if kuraFrame:IsShown() then kuraFrame:Hide() return end
    kuraFrame:Show()
    kuraFrame:Raise()
    if not DefterdarKura or #DefterdarKura == 0 then kuraFrame.openPaste() end
  end

  local events = CreateFrame("Frame")
  for _, event in ipairs({ "CHAT_MSG_SYSTEM", "WHO_LIST_UPDATE", "GROUP_ROSTER_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    events:RegisterEvent(event)
  end
  events:SetScript("OnEvent", function(_, event, text)
    if not kuraFrame then return end
    if event == "CHAT_MSG_SYSTEM" then onReply(text)
    elseif event == "WHO_LIST_UPDATE" then onWho()
    else draw() end
  end)
  C_Timer.NewTicker(3, function() if kuraFrame then draw() end end)
end

-- ---------- Dusen itemler ve reserve edenler ----------
local dropFrame
local drops, takenAt = {}, {}   -- dusenler: { id, link, n } ; takenAt: son verilme zamani

local dismissed = false         -- X ile gizlendi: dusenler ve roll silinmez
local announcedAt = {}   -- otomatik duyurulanlar: item -> zaman

-- calm: raid warning yerine raid sohbeti (geri sayim)
local function say(text, calm)
  if demo then print("|cffff7f00[Demo]|r " .. text) return end
  if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
    if calm then return end
    print(T("Defterdar: şu an sohbete yazılamıyor, savaş bitince tekrar dene"))
    return
  end
  local channel = IsInRaid() and (calm and "RAID" or "RAID_WARNING")
    or IsInGroup() and "PARTY"
  if not channel then print(text) return end   -- tek basina: yalnizca kendine gosterir
  local send = C_ChatInfo.SendChatMessage or SendChatMessage
  send(text, channel)
end

-- liste yoksa pencere yalnizca loot'u yonetene acilir (MS / OS roll icin)
local function tracking()
  return demo ~= nil or srActive() or (inCharge() and (IsInRaid() or testMode))
end

-- grupta olup item'i reserve edenler, oyundaki adlariyla
-- bu dususte ayni item'i zaten alan, kalan kopyalar icin sayilmaz
local function presentReservers(d)
  if not srActive() then return {} end
  local out, group = {}, groupNames()
  local who = srList().items[d.id] or {}
  for _, name in ipairs(group) do
    local key = srKey(name, group)
    if key and who[key] and not d.won[nameKey(name)] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

-- ---------- Roll takibi ----------
-- ayni anda tek item'in roll'u izlenir: son duyurulan
local roll, rollFrame, giveFrame, drawRolls

local ROLL_PATTERN = "^" .. (RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)")
  :gsub("%%%d%$", "%%"):gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")

-- names: roll atabilecekler (SR ya da esitlik) ; nil: gruptaki herkes
-- carried: esitlikten once roll atanlar, onlar da kaybeden sayilir
local function beginRoll(d, stage, names, tie, carried)
  local allowed
  if names then
    allowed = {}
    for _, name in ipairs(names) do allowed[nameKey(name)] = name end
  end
  -- tek kisi reserve attiysa sure yok: item zaten onun
  local timed = DefterdarAyar.sure > 0 and not (names and #names < 2)
  roll = { carried = carried or {}, ends = timed and GetTime() + DefterdarAyar.sure or nil, counted = 6, drop = d, stage = stage, allowed = allowed, tie = tie, list = {}, seen = {}, bad = {}, offset = 0, t = GetTime() }
  drawRolls()
  if demo then demoRolls(names) end
end

-- ilk 3 kisi, puan eklenmis toplamla: "Sonuç: Ayse Demir 55 (45+10), Mert Kaya 50"
local function sayResult()
  if #roll.list == 0 or not inCharge() then return end
  local out = {}
  for k = 1, math.min(3, #roll.list) do
    local one = roll.list[k]
    out[k] = one.name .. " " .. one.value .. (one.bonus > 0 and " (" .. one.raw .. "+" .. one.bonus .. ")" or "")
  end
  local first, second = roll.list[1], roll.list[2]
  local tie = second and first.value == second.value
  roll.told = true
  say(T(tie and "Sonuç (eşitlik): " or "Sonuç: ") .. table.concat(out, ", "), true)
end

local function closeRoll(text)
  roll.closed = true
  say(T(text), true)
  sayResult()
  drawRolls()
end

-- son 5 saniye sohbette sayilir, sure bitince gelenler gecersizdir
local function tickRoll()
  if not roll or not roll.ends or roll.closed then return end
  local left = math.ceil(roll.ends - GetTime())
  if left <= 0 then
    closeRoll("Roll kapandı")
  elseif left <= 5 and left < roll.counted then
    roll.counted = left
    say(tostring(left), true)
  end
  if rollFrame then rollFrame.showClock() end
end

local function rollSuffix()
  return DefterdarAyar.sure > 0 and string.format(T(" (%d sn)"), DefterdarAyar.sure) or ""
end

local function onRoll(text)
  if not roll or not inCharge() or not text or (issecretvalue and issecretvalue(text)) then return end
  local who, value, low, high = text:match(ROLL_PATTERN)
  if not who then return end
  local name = identity(who)
  local key = nameKey(name)
  local member = false
  for _, one in ipairs((groupNames())) do member = member or nameKey(one) == key end
  local why
  if not member then why = "grupta yok"
  elseif roll.drop.won[key] and roll.stage ~= "DE" then why = "bu itemi aldı"
  elseif roll.allowed and not roll.allowed[key] then why = roll.tie and "eşitlikte değil" or "SR yok"
  elseif low ~= "1" or high ~= "100" then why = "1-100 değil"
  elseif roll.seen[key] then why = "ikinci roll"
  elseif roll.closed then why = "geç kaldı" end
  if why then
    roll.bad[#roll.bad + 1] = { name = name, value = value .. " (" .. low .. "-" .. high .. ")", why = why }
  else
    roll.seen[key] = true
    -- puan yalnizca SR roll'una eklenir ; esitlik roll'u puansiz atilir
    local bonus = roll.stage == "SR" and not roll.tie and bonusOf(name) or 0
    roll.list[#roll.list + 1] = { name = name, raw = tonumber(value), bonus = bonus, value = tonumber(value) + bonus }
    table.sort(roll.list, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      return a.name < b.name
    end)
    -- SR ya da esitlikte beklenen kalmadiysa sure dolmadan kapanir
    if roll.ends and roll.allowed then
      local waiting = false
      for one in pairs(roll.allowed) do waiting = waiting or not roll.seen[one] end
      if not waiting then closeRoll("Herkes attı, roll kapandı") return end
    end
  end
  drawRolls()
end

-- en yuksek roll'da esitlik varsa o puan
local function tiedValue()
  local first, second = roll.list[1], roll.list[2]
  return first and second and first.value == second.value and first.value or nil
end

local function gotBefore(name, id)
  for _, e in ipairs(book()) do
    if e.i == id and e.d == 0 and e.k ~= "DE" and nameKey(e.p) == nameKey(name) then return true end
  end
end

-- item'i oyunun Master Loot fonksiyonuyla verir; loot penceresi acik olmali
local function handOut(d, name, stage)
  if demo then
    given[d.id] = { nameKey(name), stage, GetTime() }
    onLoot(d.link, name)
    return
  end
  if not (GiveMasterLoot and GetMasterLootCandidate) then
    print(T("Defterdar: bu grupta Master Loot kullanılamıyor, itemi oyunun menüsünden ver"))
    return
  end
  local slots, anyone = 0, false
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    if link and tonumber(link:match("item:(%d+)")) == d.id then
      slots = slots + 1
      for k = 1, 40 do
        local candidate = GetMasterLootCandidate(slot, k)
        anyone = anyone or candidate ~= nil
        if candidate and nameKey(identity(candidate)) == nameKey(name) then
          given[d.id] = { nameKey(name), stage, GetTime() }
          GiveMasterLoot(slot, k)
          return
        end
      end
    end
  end
  if slots == 0 then print(T("Defterdar: önce cesedi açıp loot penceresini aç"))
  elseif not anyone then print(T("Defterdar: bu grupta Master Loot kullanılamıyor, itemi oyunun menüsünden ver"))
  else print(string.format(T("Defterdar: %s aday listesinde yok, uzakta ya da çevrimdışı olabilir"), name)) end
end

local function confirmGive(d, name, stage)
  if not giveFrame then
    local f = popup(UIParent, "DefterdarGive", 360, 136, "Item ver")
    f.what = label(f, "GameFontHighlight", "")
    f.what:SetPoint("TOP", 0, -44)
    f.who = label(f, "GameFontNormal", "")
    f.who:SetPoint("TOP", 0, -66)
    button(f, "Evet", 100, 70, -100, function()
      f:Hide()
      handOut(f.d, f.person, f.stage)
    end)
    button(f, "Hayır", 100, 190, -100, function() f:Hide() end)
    giveFrame = f
  end
  local f = giveFrame
  f.d, f.person, f.stage = d, name, stage
  f.what:SetText(string.format(T("%s bu kişiye verilsin mi?"), d.link))
  f.who:SetText(painted(name) .. "   " .. stage)
  f:Show()
end

-- Oyun baskalarinin meslegini yalnizca guild uyeleri icin soyler (C_Club). Instance icinde savasta
-- bu liste gizlenir: okunabildigi son hali kullanilir
gate.scan = function()
  if not (C_Club and C_Club.GetGuildClubId and C_Club.GetClubMembers and C_Club.GetMemberInfo) then return end
  local hidden = issecretvalue or function() return false end
  local good, found = pcall(function()
    local club = C_Club.GetGuildClubId()
    local ids = club and C_Club.GetClubMembers(club)
    if hidden(ids) or type(ids) ~= "table" or #ids == 0 then return end
    local out = {}
    for _, id in ipairs(ids) do
      local one = C_Club.GetMemberInfo(club, id)
      if hidden(one) then return end
      if one then
        if hidden(one.name) or hidden(one.profession1ID) or hidden(one.profession2ID) then return end
        -- 333: Enchanting
        if one.name and (one.profession1ID == 333 or one.profession2ID == 333) then out[nameKey(identity(one.name))] = identity(one.name) end
      end
    end
    return out
  end)
  if good and found then gate.enchanters = found end
end

local function whisper(name, text)
  if demo then print("|cffff80ff[Demo] " .. name .. ":|r " .. text) return end
  if name == me() then print(text) return end
  if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
    print(string.format(T("Defterdar: savaşta fısıldanamadı, %s kişisine sen söyle: %s"), name, text))
    return
  end
  local send = C_ChatInfo.SendChatMessage or SendChatMessage
  send(text, "WHISPER", nil, whisperName(name))
end

-- item enchanter'in cantasina girince iki tarafa haber verilir
gate.winners = {}   -- item id -> materyalleri kazanan
gate.tellMats = function(link, id, enchanter)
  local winner = gate.winners[id]
  gate.winners[id] = nil
  if not winner then return end
  if nameKey(winner) == nameKey(enchanter) then
    whisper(winner, string.format(T("[Defterdar] %s DE için sana verildi, materyaller senin."), link))
    return
  end
  whisper(enchanter, string.format(T("[Defterdar] %s DE için sana verildi. Materyalleri kazanan: %s"), link, winner))
  whisper(winner, string.format(T("[Defterdar] %s materyallerini kazandın. Item DE için şu kişiye verildi: %s"), link, enchanter))
end

-- DE: item enchanter'a verilir, materyaller roll'u kazananindir
local function confirmMats(d, name)
  if not gate.mats then
    local f = popup(UIParent, "DefterdarMats", 360, 370, "DE için ver")
    f.what = label(f, "GameFontHighlight", "")
    f.what:SetPoint("TOP", 0, -44)
    f.who = label(f, "GameFontNormal", "")
    f.who:SetPoint("TOP", 0, -64)
    f.note = label(f, "GameFontNormalSmall", "", RENK.soluk)
    f.note:SetPoint("TOP", 0, -88)
    f.rows, f.offset = {}, 0
    for k = 1, 9 do
      local row = CreateFrame("Frame", nil, f)
      row:SetSize(328, 22)
      row:SetPoint("TOPLEFT", 16, -108 - (k - 1) * 22)
      fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
      row.who = label(row, "GameFontHighlightSmall", "")
      row.who:SetPoint("LEFT", 6, 0)
      row.who:SetWidth(265)
      row.who:SetJustifyH("LEFT")
      row.who:SetWordWrap(false)
      button(row, "Ver", 50, 277, 0, function()
        -- enchanter olarak gorunmeyen biri secildiyse hatirlanir ; materyali kazanan haric
        if not row.known and row.name ~= f.winner then DefterdarAyar.deci[row.name] = true end
        f:Hide()
        gate.winners[f.d.id] = f.winner
        handOut(f.d, row.name, "DE")
      end)
      f.rows[k] = row
    end
    f.draw = function()
      local names, list = groupNames(), {}
      for _, one in ipairs(names) do
        local known = demo and (one == "Oswin Thorne" or one == "Ilsa Greywater") and "Enchanter" or gate.enchanters and gate.enchanters[nameKey(one)] and "Enchanter" or DefterdarAyar.deci[one] and "daha önce seçildi"
        list[#list + 1] = { name = one, known = known }
      end
      local count = 0
      for _, one in ipairs(list) do if one.known then count = count + 1 end end
      local everyone = f.all or count == 0
      for k = #list, 1, -1 do if not everyone and not list[k].known then table.remove(list, k) end end
      table.sort(list, function(a, b)
        if (a.known ~= nil and a.known ~= false) ~= (b.known ~= nil and b.known ~= false) then return a.known and true or false end
        return a.name < b.name
      end)
      f.offset = math.max(0, math.min(f.offset, #list - #f.rows))
      for k, row in ipairs(f.rows) do
        local one = list[k + f.offset]
        row:SetShown(one ~= nil)
        if one then
          row.name, row.known = one.name, one.known
          row.who:SetText(painted(one.name) .. (one.known and "  " .. RENK.hexSoluk .. T(one.known) .. "|r" or ""))
        end
      end
      f.note:SetText(count == 0 and T("Raidde enchanter bulunamadı, herkes listelendi") or T("Item'i kim DE edecek?"))
      f.more:SetShown(count > 0)
      f.more:SetText(T(f.all and "Yalnızca enchanter'lar" or "Bütün raid"))
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
      f.offset = f.offset - delta
      f.draw()
    end)
    f.more = button(f, "", 158, 16, -330, function()
      f.all, f.offset = not f.all, 0
      f.draw()
    end)
    button(f, "Kazanana ver", 158, 186, -330, function()
      f:Hide()
      gate.winners[f.d.id] = f.winner
      handOut(f.d, f.winner, "DE")
    end)
    gate.mats = f
  end
  gate.scan()
  local f = gate.mats
  f.d, f.winner, f.all, f.offset = d, name, false, 0
  f.what:SetText(d.link)
  f.who:SetText(string.format(T("Materyaller: %s"), painted(name)))
  f.draw()
  f:Show()
end

local function buildRolls()
  local f = CreateFrame("Frame", "DefterdarRolls", dropFrame)
  f:SetPoint("TOPLEFT", dropFrame, "BOTTOMLEFT", 0, -6)
  f:EnableMouse(true)
  panel(f, "")
  f.rows = {}
  for k = 1, 10 do
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(374, 22)
    row:SetPoint("TOPLEFT", 12, -38 - (k - 1) * 22)
    fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
    row.who = label(row, "GameFontHighlightSmall", "")
    row.who:SetPoint("LEFT", 6, 0)
    row.who:SetWidth(248)
    row.who:SetJustifyH("LEFT")
    row.who:SetWordWrap(false)
    row.value = label(row, "GameFontHighlight", "")
    row.value:SetPoint("RIGHT", -56, 0)
    button(row, "Ver", 44, 328, 0, function()
      if roll.stage == "DE" then confirmMats(roll.drop, row.name) else confirmGive(roll.drop, row.name, roll.stage) end
    end)
    f.rows[k] = row
  end
  f.empty = label(f, "GameFontNormalSmall", "henüz roll yok", RENK.soluk)
  f.empty:SetPoint("TOPLEFT", 18, -42)
  f.bad = CreateFrame("Frame", nil, f)
  f.bad:SetSize(150, 20)
  f.bad:SetPoint("BOTTOMLEFT", 14, 8)
  f.bad:EnableMouse(true)
  f.bad.text = label(f.bad, "GameFontNormalSmall", "", RENK.soluk)
  f.bad.text:SetPoint("LEFT")
  f.bad:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for _, one in ipairs(roll.bad) do
      GameTooltip:AddDoubleLine(painted(one.name), one.value .. "  " .. T(one.why), 1, 1, 1, 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
  end)
  f.bad:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.tie = button(f, "Eşitlik rollu", 110, 0, 0, function()
    local value, names = tiedValue(), {}
    if not value then return end
    for _, one in ipairs(roll.list) do
      if one.value == value then names[#names + 1] = one.name end
    end
    say(string.format(T("%s - eşitlik: %s - tekrar roll atın"), roll.drop.link, table.concat(names, ", ")) .. rollSuffix())
    local carried = roll.carried
    for _, one in ipairs(roll.list) do carried[nameKey(one.name)] = carried[nameKey(one.name)] or one end
    beginRoll(roll.drop, roll.stage, names, true, carried)
  end)
  f.tie:ClearAllPoints()
  f.tie:SetPoint("BOTTOMRIGHT", -12, 8)
  f.title:SetWidth(245)
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)
  f.clock = label(f, "GameFontHighlight", "")
  f.clock:SetPoint("TOPRIGHT", -38, -9)
  f.showClock = function()
    if not roll or not roll.ends then f.clock:SetText("") return end
    local left = math.max(0, math.ceil(roll.ends - GetTime()))
    f.clock:SetText(roll.closed and "|cffff5555" .. T("kapandı") .. "|r" or (left <= 5 and "|cffff5555" or "|cff55dd55") .. left .. "|r")
  end
  f.more = button(f, "+10 sn", 60, 0, 0, function()
    roll.ends = math.max(GetTime(), roll.ends) + 10
    roll.closed, roll.counted = nil, 6
    say(string.format(T("Süre %d saniye uzadı"), 10), true)
    drawRolls()
  end)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    if roll then roll.offset = roll.offset - delta drawRolls() end
  end)
  -- X yalnizca gizler, roll arkada surer ; item'in yesil butonu geri acar
  f.onClose = function()
    if not roll then return end
    roll.hidden = true
    print(string.format(T("Defterdar: roll gizlendi ama sürüyor, geri açmak için yeşil %s butonuna bas"), roll.stage))
  end
  return f
end

drawRolls = function()
  if not roll or not dropFrame then
    if rollFrame then rollFrame:Hide() end
    return
  end
  rollFrame = rollFrame or buildRolls()
  local f, tied = rollFrame, tiedValue()
  -- once roll atanlar, sonra beklenenler
  local all = {}
  for k, one in ipairs(roll.list) do all[k] = one end
  local waiting = {}
  for key, name in pairs(roll.allowed or {}) do
    if not roll.seen[key] then waiting[#waiting + 1] = { name = name } end
  end
  table.sort(waiting, function(a, b) return a.name < b.name end)
  for _, one in ipairs(waiting) do all[#all + 1] = one end
  roll.offset = math.max(0, math.min(roll.offset, #all - #f.rows))
  local points = lootPoints(raidName(), nightOf(GetServerTime()))
  for k, row in ipairs(f.rows) do
    local place = k + roll.offset
    local one = all[place]
    row:SetShown(one ~= nil)
    if one then
      row.name = one.name
      local bonus = one.bonus or (roll.stage == "SR" and not roll.tie and bonusOf(one.name, points)) or 0
      row.who:SetText((one.value and place .. ". " or "    ") .. painted(one.name) ..
        (bonus > 0 and " |cff55dd55+" .. bonus .. "|r" or "") ..
        (roll.stage ~= "DE" and gotBefore(one.name, roll.drop.id) and "|cffffaa33" .. T(" (daha önce aldı)") .. "|r" or "") ..
        (one.value and one.value == tied and "|cffffaa33" .. T("  (eşit)") .. "|r" or ""))
      local winner = place == 1 and one.value and not tied
      local extra = one.value and bonus > 0 and "|cff7a8090" .. one.raw .. "+" .. bonus .. " = |r" or ""
      row.value:SetText(extra .. (one.value and (winner and "|cff55dd55" .. one.value .. "|r" or tostring(one.value)) or "|cff7a8090" .. T("bekleniyor") .. "|r"))
    end
  end
  f.title:SetText(string.format(T("Roll: %s"), roll.stage) .. "   " .. roll.drop.link)
  f.empty:SetShown(#all == 0)
  f.bad:SetShown(#roll.bad > 0)
  f.bad.text:SetText(string.format(T("%d geçersiz roll"), #roll.bad))
  f.tie:SetShown(tied ~= nil)
  f.more:SetShown(roll.ends ~= nil)
  f.more:ClearAllPoints()
  f.more:SetPoint("BOTTOMRIGHT", tied and -128 or -12, 8)
  f.showClock()
  local foot = (#roll.bad > 0 or tied or roll.ends) and 32 or 8
  f:SetSize(398, 40 + math.max(1, math.min(#all, #f.rows)) * 22 + foot)
  f:SetShown(not roll.hidden)
end

-- sira: once SR, SR yoksa MS, MS de yoksa OS ; asama = "SR", "MS", "OS" ; kimse istemezse "DE"
-- sohbet satiri en fazla 255 bayt: isimler sigmazsa birden cok mesaja bolunur
local function announce(d, stage)
  if not inCharge() then return end   -- pencere acikken liderlik devredildi
  local names = presentReservers(d)
  d.stage = stage
  lastStage[d.id] = { stage, GetTime() }
  -- birden fazla dustuyse her kopya ayri roll'lanir: "(1/2)"
  local link = d.link .. (d.total > 1 and " (" .. (d.total - d.n + 1) .. "/" .. d.total .. ")" or "")
  if stage == "MS" then
    say(string.format(T(#names == 0 and "%s - SR yok, MS roll atın" or "%s - MS roll atın"), link) .. rollSuffix())
  elseif stage == "OS" then
    say(string.format(T("%s - MS yok, OS roll atın"), link) .. rollSuffix())
  elseif stage == "DE" then
    say(string.format(T("%s - DE edilecek, materyaller için roll atın"), link) .. rollSuffix())
  elseif #names == 1 then
    say(string.format(T("%s - SR: %s"), link, names[1]))
  else
    local function line(list) return string.format(T("%s - SR (%d): %s - roll atın"), link, #names, list) .. rollSuffix() end
    local list = ""
    local points = lootPoints(raidName(), nightOf(GetServerTime()))
    for _, name in ipairs(names) do
      local bonus = bonusOf(name, points)
      if bonus > 0 then name = name .. " (+" .. bonus .. ")" end
      local longer = list == "" and name or list .. ", " .. name
      if #line(longer) > 250 and list ~= "" then
        say(line(list))
        longer = name
      end
      list = longer
    end
    say(line(list))
  end
  if stage == "SR" then announcedAt[d.id] = GetTime() end
  beginRoll(d, stage, stage == "SR" and names or nil)
end

local drawDrops, restartFrame

-- roll atilmisken baska bir duyuru onlari siler: once sorulur
local function pressStage(d, stage)
  if roll and roll.hidden and roll.drop == d and roll.stage == stage then
    roll.hidden = nil
    drawRolls()
    return
  end
  if not (roll and #roll.list > 0) then
    announce(d, stage)
    drawDrops()
    return
  end
  if not restartFrame then
    local f = popup(UIParent, "DefterdarRestart", 420, 150, "Roll'u sil")
    f.what = label(f, "GameFontHighlight", "")
    f.what:SetPoint("TOP", 0, -46)
    f.note = label(f, "GameFontNormalSmall", "")
    f.note:SetPoint("TOP", 0, -74)
    button(f, "Evet", 110, 90, -112, function()
      f:Hide()
      -- soru acikken item verildiyse artik yapilacak is yok
      if not tContains(drops, f.d) then return end
      announce(f.d, f.stage)
      drawDrops()
    end, RENK.sil, RENK.silUzeri)
    button(f, "Hayır", 110, 220, -112, function() f:Hide() end)
    restartFrame = f
  end
  local f = restartFrame
  f.d, f.stage = d, stage
  f.what:SetText(roll.drop.link .. "  " .. roll.stage)
  f.note:SetText("|cffff5555" .. string.format(T("Bu item için atılan %d roll silinecek, emin misin?"), #roll.list) .. "|r")
  f:Show()
end

drawDrops = function()
  if #drops == 0 or not tracking() then
    if dropFrame then dropFrame:Hide() end
    return
  end
  if not dropFrame then
    local f = CreateFrame("Frame", "DefterdarDrops", UIParent)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    local at = DefterdarAyar.srYer
    if at then f:SetPoint(at[1], UIParent, at[2], at[3], at[4]) else f:SetPoint("LEFT", 40, 80) end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      local point, _, relative, x, y = self:GetPoint()
      DefterdarAyar.srYer = { point, relative, x, y }
    end)
    f.onClose = function()
      dismissed = true
      print(T("Defterdar: loot ekranı gizlendi, hiçbir şey silinmedi. Geri açmak için bosa tıkla ya da /dd loot yaz"))
    end
    panel(f, "Düşen itemler")
    if demo then f.title:SetText(T("Düşen itemler") .. "  |cffff5555DEMO|r") end
    f.rows = {}
    dropFrame = f
  end
  local y = -42
  for k = 1, math.max(#drops, #dropFrame.rows) do
    local row = dropFrame.rows[k]
    if not row then
      row = CreateFrame("Frame", nil, dropFrame)
      row:SetSize(370, 16)
      row:EnableMouse(true)
      row.item = label(row, "GameFontHighlight", "")
      row.item:SetPoint("LEFT", 0, 0)
      row.item:SetWidth(216)
      row.item:SetJustifyH("LEFT")
      row.item:SetWordWrap(false)
      row.stages = {}
      for n, stage in ipairs(TURLER) do
        row.stages[stage] = button(row, stage, 34, 222 + (n - 1) * 37, 3, function()
          pressStage(row.drop, stage)
        end)
      end
      row.names = label(row, "GameFontHighlightSmall", "")
      row.names:SetPoint("TOPLEFT", 8, -18)
      row.names:SetWidth(358)
      row.names:SetJustifyH("LEFT")
      row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.id)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() GameTooltip:Hide() end)
      dropFrame.rows[k] = row
    end
    local d = drops[k]
    row:SetShown(d ~= nil)
    if d then
      local text, count = reservers(d.id)
      row.id, row.drop = d.id, d
      -- son duyurulan asama yesil ; SR butonu yalnizca grupta reserve eden varsa
      for stage, b in pairs(row.stages) do
        b:SetShown(inCharge())
        b:SetText(d.stage == stage and "|cff55dd55" .. stage .. "|r" or stage)
      end
      row.stages.SR:SetShown(inCharge() and #presentReservers(d) > 0)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 14, y)
      row.item:SetText(d.link .. (d.n > 1 and "  x" .. d.n or "") .. (count > 0 and "  " .. RENK.hexVurgu .. "SR " .. count .. "|r" or ""))
      row.names:SetText(text ~= "" and text or "|cff7a8090" .. T("reserve yok") .. "|r")
      y = y - 18 - (row.names:GetStringHeight() or 12) - 10
    end
  end
  dropFrame:SetSize(398, 6 - y)
  dropFrame:SetShown(not dismissed)
end

-- reserve edilmis ya da kaydedilecek kalitede olan item'ler gosterilir
local function addDrop(link, n)
  local id = tonumber(link:match("item:(%d+)"))
  if not id then return end
  local quality = C_Item.GetItemQualityByID(link)
  if not demo and not pooled(id) and not (srActive() and (srList().items[id] or srList().hard[id])) and (quality or 0) < (testMode and 2 or MIN_KALITE) then return end
  for _, d in ipairs(drops) do
    if d.id == id then
      d.n, d.total = math.max(d.n, n), math.max(d.total, n)
      return
    end
  end
  drops[#drops + 1] = { id = id, link = link, n = n, total = n, won = {} }
  return true
end

-- loot penceresi acildi: kimin acmasi gerektigi loot yontemine gore degisir
-- otomatik duyuru sirayla gider: bir item verilmeden digeri duyurulmaz, yoksa roll'lar karisir
-- cesedi tekrar acinca 5 dakika icinde tekrarlamaz
local BEKLEME = 10      -- item verildikten sonra siradaki otomatik duyuruya kadar saniye
local waitUntil = 0

local function announceNext()
  if GetTime() < waitUntil then return end
  if roll or not DefterdarAyar.duyur or not (demo or IsInRaid() and UnitIsGroupLeader("player")) then return end
  for _, d in ipairs(drops) do
    if GetTime() - (announcedAt[d.id] or -999) > 300 and #presentReservers(d) > 0 then
      dismissed = false
      announce(d, "SR")
      drawDrops()
      return
    end
  end
end

local function onLootWindow()
  if not tracking() then return end
  local seen, here = {}, false
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    if link and not (issecretvalue and issecretvalue(link)) then
      local id = link:match("item:(%d+)")
      if id then
        seen[id] = seen[id] or { link = link, n = 0 }
        seen[id].n = seen[id].n + 1
      end
    end
  end
  local fresh = false   -- bu ceset yeni bir item getirdi mi
  for _, one in pairs(seen) do fresh = addDrop(one.link, one.n) or fresh end
  -- gizlenmisken yeni ceset: oncekinden kalan sahipsiz item'ler duser ; ayni ceset kaldigi yerden acilir
  for k = #drops, 1, -1 do
    local d = drops[k]
    if seen[tostring(d.id)] then
      here = true
    elseif dismissed and fresh and not (roll and roll.drop == d and GetTime() - roll.t <= 180) then
      if roll and roll.drop == d then roll = nil end
      table.remove(drops, k)
    end
  end
  if here then
    dismissed = false
    if roll then roll.hidden = nil end
  end
  table.sort(drops, function(a, b) return a.id < b.id end)
  drawDrops()
  -- onceki cesette sahipsiz kalan eski roll yeni duyuruyu engellemesin
  if roll and fresh and not seen[tostring(roll.drop.id)] and GetTime() - roll.t > 180 then roll = nil end
  drawRolls()
  announceNext()
end

-- raid uyarisinda paylasilan ya da roll'a cikan item
local function onAnnounce(text)
  if not tracking() or not text or (issecretvalue and issecretvalue(text)) then return end
  for link in text:gmatch("|c.-|Hitem:.-|h|r") do
    local id = tonumber(link:match("item:(%d+)"))
    -- "X kazandi: [item]" duyurusu verilen item'i geri getirmesin
    if GetTime() - (takenAt[id] or -999) > 30 and addDrop(link, 1) then dismissed = false end
  end
  drawDrops()
end

-- SR'da roll atip kazanamayanlar ; reserve edip roll atmayan yazilmaz
local function losersOf(winner)
  if roll.stage ~= "SR" then return end
  local all, out = {}, {}
  for key, one in pairs(roll.carried) do all[key] = one end
  for _, one in ipairs(roll.list) do all[nameKey(one.name)] = all[nameKey(one.name)] or one end
  all[nameKey(winner)] = nil
  for _, one in pairs(all) do out[#out + 1] = one end
  table.sort(out, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.name < b.name
  end)
  for k, one in ipairs(out) do out[k] = one.name:gsub("[=;]", " ") .. "=" .. one.raw .. (one.bonus > 0 and "+" .. one.bonus or "") end
  return #out > 0 and table.concat(out, ";") or nil
end

dropTaken = function(id, player)
  takenAt[id] = GetTime()
  for k, d in ipairs(drops) do
    if d.id == id then
      d.n = d.n - 1
      local losers
      if roll and roll.drop == d then
        losers = losersOf(player)
        if not roll.told and #roll.list > 1 then sayResult() end   -- suresiz roll ya da erken verilen item
        roll = nil
      end
      if d.n < 1 then
        table.remove(drops, k)
      else
        -- kalan kopya icin sifirdan duyuru ve roll ; alan kisi tekrar katilamaz
        if d.stage ~= "DE" then d.won[nameKey(player)] = true end   -- DE'de item'i enchanter alir
        d.stage, announcedAt[id] = nil, nil
      end
      drawDrops()
      drawRolls()
      -- bu arada gelen gec roll'lar hicbir item'e sayilmaz ; elle duyuru beklemez
      waitUntil = GetTime() + BEKLEME
      C_Timer.After(BEKLEME + 0.1, announceNext)
      return losers
    end
  end
end

-- ---------- Yedek al / yukle ----------
-- yedekten yukleme: silinmis kayit geri acilir ve diger liderlere de gider
local function restore(r)
  local e = find(r)
  if not (e and e.d == 1 and r.d == 0) then
    merge(r)
    return false
  end
  local uid, u = e.uid, e.u
  for k, v in pairs(r) do e[k] = v end
  e.uid, e.u = uid, u
  change(e)
  return true
end

local function makeBackup(parent)
  local f = popup(parent, "DefterdarBackup", 620, 400, "Yedek")
  local status = label(f, "GameFontNormalSmall", "", RENK.soluk)
  status:SetPoint("TOPRIGHT", -14, -46)
  local box = pasteBox(f)

  button(f, "Yedek Al", 100, 14, -40, function()
    local out = {}
    -- sadece listede duran kayitlar; silinenler yedege girmez
    for _, e in ipairs(book()) do
      if e.d == 0 then out[#out + 1] = encode(e, "^") end
    end
    box:SetText(table.concat(out, "\n"))
    box:SetFocus()
    box:HighlightText()
    status:SetText(string.format(T("%d kayıt - Ctrl+C ile kopyalayıp bir dosyaya kaydet"), #out))
  end)
  button(f, "Yedekten Yükle", 100, 120, -40, function()
    local before, read, bad, back = #book(), 0, 0, 0
    local redraw = refresh
    refresh = nil
    for line in box:GetText():gmatch("[^\r\n]+") do
      local r = decode(line, "^")
      if r then
        if restore(r) then back = back + 1 end
        read = read + 1
      else
        bad = bad + 1
      end
    end
    refresh = redraw
    refresh()
    status:SetText(string.format(T("%d satır okundu, %d yeni, %d geri geldi, %d hatalı"), read, #book() - before, back, bad))
  end)

  return function()
    box:SetText("")
    status:SetText(T("Yedeği Ctrl+V ile yapıştırıp Yedekten Yükle'ye bas"))
    f:Show()
    box:SetFocus()
  end
end

-- ---------- SR kaybedenler ----------
local function lossesOf(records)
  local out, wins = {}, lastWins()
  -- ayni gece ayni item'i SR ile alanlar: kisi + item + gece -> zaman
  local same = {}
  for _, e in ipairs(book()) do
    if e.d == 0 and e.k == "SR" then
      local key = nameKey(e.p) .. e.i .. nightOf(e.t)
      same[key] = math.max(same[key] or 0, e.t)
    end
  end
  for _, e in ipairs(records) do
    eachLoss(e, function(name, value, bonus, given)
      -- sonraki kopyayi kazandiysa kaybeden sayilmaz ; puani verilmeden SR item'i aldiysa da listeden duser
      if e.t <= (same[nameKey(name) .. e.i .. nightOf(e.t)] or 0) then return end
      if not given and e.t <= (wins[nameKey(name)] or 0) then return end
      out[#out + 1] = { g = given, e = e, p = name, v = value, b = bonus, n = e.n, i = e.i, w = e.p, r = e.r, l = e.l, t = e.t }
    end)
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    if a.v ~= b.v then return a.v > b.v end
    return a.p < b.p
  end)
  return out
end

local function dropLoss(one)
  local keep = {}
  for part in one.e.s:gmatch("[^;]+") do
    if part:match("^[^=]+") ~= one.p then keep[#keep + 1] = part end
  end
  one.e.s = table.concat(keep, ";")
  change(one.e)
end

-- kayba puan verir (t: zaman) ya da geri alir (nil)
local function markLoss(one, t)
  local parts = {}
  for part in one.e.s:gmatch("[^;]+") do
    if part:match("^[^=]+") == one.p then part = part:gsub("@%d*$", "") .. (t and "@" .. t or "") end
    parts[#parts + 1] = part
  end
  one.e.s = table.concat(parts, ";")
  change(one.e)
end

-- kayiplari siler ; bunlardan gelen puanlar once "LP" kaydina cevrilir ki kaybolmasin
local function clearLosses(records)
  local now = GetServerTime()
  local night = nightOf(now)
  local before, raidOf = lootPoints(), {}
  for _, e in ipairs(records) do
    if e.d == 0 and nightOf(e.t) == night then
      eachLoss(e, function(name) raidOf[nameKey(name)] = e.r end)
    end
  end
  local tonight = {}
  for key, raid in pairs(raidOf) do
    local one = lootPoints(raid, night)[key]
    tonight[key] = one and one.points or 0
  end
  local changed = {}
  for _, e in ipairs(records) do
    if e.d == 0 and e.s and e.s ~= "" then
      e.s = ""
      changed[#changed + 1] = e
    end
  end
  local after = lootPoints()
  for key, one in pairs(before) do
    if one.points ~= (after[key] and after[key].points or 0) then
      local lp = create(now, 0, one.p, tostring(one.points), 1, raidOf[key] or "-", "-", "LP")
      if tonight[key] then
        lp.s = tostring(tonight[key])
        change(lp)
      end
    end
  end
  for _, e in ipairs(changed) do change(e) end
end

local function makeLosses(parent, onExcel)
  local f = popup(parent, "DefterdarLosses", 890, 420, "SR Kaybedenler")
  local COLS = { { "Karakter", 8, 150 }, { "Item", 164, 200 }, { "Roll", 370, 48 }, { "Kazanan", 424, 134 }, { "Raid", 564, 108 }, { "Tarih", 678, 70 }, { "Puan", 760, 60 } }
  local rows, list, records, offset = {}, {}, {}, 0
  local count = label(f, "GameFontNormalSmall", "", RENK.soluk)
  count:SetPoint("BOTTOMLEFT", 14, 14)
  local allButton, clearButton
  local function line(y, k)
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(866, 22)
    row:SetPoint("TOPLEFT", 12, y)
    row.cells = {}
    for c, col in ipairs(COLS) do
      local fs = label(row, k and "GameFontHighlightSmall" or "GameFontNormalSmall", k and "" or col[1], not k and RENK.soluk or nil)
      fs:SetPoint("LEFT", col[2], 0)
      fs:SetWidth(col[3])
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
      row.cells[c] = fs
    end
    return row
  end
  fill(line(-40), RENK.baslik)

  local function draw()
    list = lossesOf(records)
    local times, people, pending = {}, 0, 0
    for _, one in ipairs(list) do
      if not one.g then pending = pending + 1 end
      if not times[one.p] then people = people + 1 end
      times[one.p] = (times[one.p] or 0) + 1
    end
    offset = math.max(0, math.min(offset, #list - #rows))
    for k, row in ipairs(rows) do
      local one = list[k + offset]
      row.one = one
      row:SetShown(one ~= nil)
      if one then
        local values = { painted(one.p) .. (times[one.p] > 1 and "  |cffffaa33x" .. times[one.p] .. "|r" or ""), colored(one),
          one.b > 0 and one.v .. "+" .. one.b or tostring(one.v), painted(one.w), one.r or "-", date("%d.%m.%Y", one.t), "" }
        for c, value in ipairs(values) do row.cells[c]:SetText(value) end
        row.give:SetText(one.g and "|cff55dd55" .. T("verildi") .. "|r" or string.format(T("+%d ver"), PUAN))
      end
    end
    count:SetText(#list > 0 and string.format(T("%d kayıp, %d kişi, %d puan bekliyor"), #list, people, pending) or T("Kayıp yok"))
    f.pending = pending
    clearButton:SetShown(#list > 0)
    allButton:SetShown(pending > 0)
    allButton:SetText(string.format(T("Hepsine ver (%d)"), pending))
  end

  for k = 1, 14 do
    local row = line(-64 - (k - 1) * 22, k)
    fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
    local hover = CreateFrame("Frame", nil, row)
    hover:SetPoint("LEFT", COLS[2][2], 0)
    hover:SetSize(COLS[2][3], 22)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self) showItem(self, row.one) end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- "verildi" tekrar tiklanirsa geri alinir
    row.give = button(row, "", 68, 756, 0, function()
      markLoss(row.one, not row.one.g and GetServerTime() or nil)
      draw()
    end)
    cross(button(row, "", 22, 838, 0, function()
      dropLoss(row.one)
      draw()
    end, RENK.buton, RENK.sil), 9)
    rows[k] = row
  end
  local excel = button(f, "Excel", 90, 0, 0, function()
    f:Hide()
    onExcel(list)
  end)
  excel:ClearAllPoints()
  excel:SetPoint("BOTTOMRIGHT", -12, 10)
  allButton = button(f, "", 120, 0, 0, function()
    local now = GetServerTime()
    for _, one in ipairs(list) do
      if not one.g then markLoss(one, now) end
    end
    draw()
  end)
  allButton:ClearAllPoints()
  allButton:SetPoint("BOTTOMRIGHT", -110, 10)

  local sure = popup(f, "DefterdarClear", 420, 150, "Kaybedenleri temizle")
  sure:SetFrameStrata("TOOLTIP")
  sure.what = label(sure, "GameFontHighlight", "")
  sure.what:SetPoint("TOP", 0, -46)
  sure.note = label(sure, "GameFontNormalSmall", "")
  sure.note:SetPoint("TOP", 0, -74)
  button(sure, "Evet", 110, 90, -112, function()
    sure:Hide()
    clearLosses(records)
    draw()
  end, RENK.sil, RENK.silUzeri)
  button(sure, "Hayır", 110, 220, -112, function() sure:Hide() end)
  clearButton = button(f, "Temizle", 80, 0, 0, function()
    sure.what:SetText(string.format(T("%d kayıp listeden silinecek, emin misin?"), #list))
    sure.note:SetText(f.pending > 0 and "|cffff5555" .. string.format(T("Dikkat: %d kaybın puanı verilmedi, puansız silinecek!"), f.pending) .. "|r"
      or "|cff55dd55" .. T("Verilen puanlar korunur.") .. "|r")
    sure:Show()
  end, RENK.buton, RENK.sil)
  clearButton:ClearAllPoints()
  clearButton:SetPoint("BOTTOMRIGHT", -238, 10)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 draw() end)
  return function(current)
    records, offset = current, 0
    sure:Hide()
    draw()
    f:Show()
  end
end

-- ---------- Loot puani penceresi ----------
local function makePoints(parent)
  local f = popup(parent, "DefterdarPoints", 420, 420, "Loot Puanı")
  local who = input(f, "Karakter Adı-Soyadı", 200, 14, -40)
  local value = input(f, "Puan", 70, 224, -40)
  local rows, list, offset = {}, {}, 0
  local count = label(f, "GameFontNormalSmall", "", RENK.soluk)
  count:SetPoint("BOTTOMLEFT", 14, 14)

  local function draw()
    list = {}
    for _, one in pairs(lootPoints()) do
      if one.points > 0 then list[#list + 1] = one end
    end
    table.sort(list, function(a, b)
      if a.points ~= b.points then return a.points > b.points end
      return a.p < b.p
    end)
    offset = math.max(0, math.min(offset, #list - #rows))
    for k, row in ipairs(rows) do
      local one = list[k + offset]
      row.one = one
      row:SetShown(one ~= nil)
      if one then
        row.who:SetText(painted(one.p))
        row.points:SetText("+" .. one.points)
        row.last:SetText(date("%d.%m.%Y", one.t))
      end
    end
    count:SetText(#list > 0 and string.format(T("%d kişi"), #list) or T("Puanı olan kimse yok"))
  end

  -- elle ayar: o andan itibaren gecerli deger
  local function set(name, points)
    create(GetServerTime(), 0, name, tostring(points), 1, "-", "-", "LP")
    draw()
  end
  local function submit()
    local name, points = shortName(who:GetText()), tonumber(strtrim(value:GetText()))
    if name == "" or not points or points < 0 or points > 1000 then return end
    set(name, math.floor(points))
    who:SetText("")
    value:SetText("")
    who:SetFocus()
  end
  local apply = button(f, "Ekle", 90, 306, -54, submit)
  apply:SetHeight(24)
  value:SetScript("OnEnterPressed", submit)
  who:SetScript("OnTabPressed", function() value:SetFocus() end)
  value:SetScript("OnTabPressed", function() who:SetFocus() end)

  for k = 1, 12 do
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(396, 22)
    row:SetPoint("TOPLEFT", 12, -92 - (k - 1) * 22)
    row:EnableMouse(true)
    fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
    row.who = label(row, "GameFontHighlightSmall", "")
    row.who:SetPoint("LEFT", 8, 0)
    row.points = label(row, "GameFontNormal", "")
    row.points:SetPoint("LEFT", 218, 0)
    row.last = label(row, "GameFontNormalSmall", "", RENK.soluk)
    row.last:SetPoint("LEFT", 290, 0)
    -- satira tiklayinca duzeltmek icin kutulara gelir
    row:SetScript("OnMouseUp", function()
      who:SetText(row.one.p)
      value:SetText(tostring(row.one.points))
      value:SetFocus()
    end)
    cross(button(row, "", 22, 370, 0, function() set(row.one.p, 0) end, RENK.buton, RENK.sil), 9)
    rows[k] = row
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 draw() end)
  return function()
    offset = 0
    who:SetText("")
    value:SetText("")
    draw()
    f:Show()
  end
end

-- ---------- Raid ozeti ----------
-- ayni gece, ayni raid, ayni lider bir raid sayilir ; gece 06:00'ya kadar onceki gune yazilir
local function makeRaids(parent, onPick)
  local f = popup(parent, "DefterdarRaids", 520, 372, "Raid Özeti")
  label(f, "GameFontNormalSmall", "Bir raid seç, listesi Excel biçiminde açılır", RENK.soluk):SetPoint("TOPLEFT", 14, -42)
  local empty = label(f, "GameFontNormal", "Veri yok", RENK.soluk)
  empty:SetPoint("CENTER")
  local rows, raids, offset = {}, {}, 0
  local function draw()
    offset = math.max(0, math.min(offset, #raids - #rows))
    for k, row in ipairs(rows) do
      local one = raids[k + offset]
      row.one = one
      row:SetShown(one ~= nil)
      if one then
        row:SetText(date("%d.%m.%Y", one.night) .. "   " .. one.r .. "   " .. one.l .. "   (" .. string.format(T("%d item"), #one.records) .. ")")
      end
    end
    empty:SetShown(#raids == 0)
  end
  for k = 1, 12 do
    rows[k] = button(f, "", 492, 14, -62 - (k - 1) * 25, function(self)
      f:Hide()
      onPick(self.one)
    end)
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 draw() end)
  return function()
    raids, offset = {}, 0
    local seen = {}
    for _, e in ipairs(book()) do
      if e.d == 0 and e.k ~= "LP" then
        local night = e.t - 6 * 3600
        local key = date("%Y%m%d", night) .. "|" .. (e.r or "-") .. "|" .. (e.l or "-")
        if not seen[key] then
          seen[key] = { night = night, r = e.r or "-", l = e.l or "-", records = {} }
          raids[#raids + 1] = seen[key]
        end
        table.insert(seen[key].records, e)
      end
    end
    for _, one in ipairs(raids) do table.sort(one.records, function(a, b) return a.t < b.t end) end
    table.sort(raids, function(a, b) return a.records[1].t > b.records[1].t end)
    draw()
    f:Show()
  end
end

-- ---------- Ayarlardaki listeler (liderler, yoksayilanlar) ----------
-- up: liste bu kadar yukarida baslar ; count: satir sayisi
local function makeList(parent, title, x, entries, add, remove, up, count)
  up, count = up or 0, count or 7
  local box = input(parent, title, 196, x, up - 320)
  local rows, offset, data = {}, 0, {}

  local function draw()
    data = entries()
    offset = math.max(0, math.min(offset, #data - #rows))
    for k, row in ipairs(rows) do
      local d = data[k + offset]
      row.key = d and d.key
      row.text:SetText(d and d.text or "")
      row:SetShown(d ~= nil)
    end
  end

  local function submit()
    local text = strtrim(box:GetText())
    if text == "" then return end
    local problem = add(text)
    parent.hint:SetText(problem and "|cffff5555" .. problem .. "|r" or T(parent.hintText))
    if problem then return end
    box:SetText("")
    draw()
  end
  button(parent, "Ekle", 60, x + 204, up - 336, submit)
  box:SetScript("OnEnterPressed", submit)

  for k = 1, count do
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(264, 22)
    row:SetPoint("TOPLEFT", x, up - 366 - (k - 1) * 22)
    fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
    row.text = label(row, "GameFontHighlightSmall", "")
    row.text:SetPoint("LEFT", 8, 0)
    row.text:SetWidth(220)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    cross(button(row, "", 24, 238, 0, function()
      remove(row.key)
      draw()
    end, RENK.buton, RENK.sil), 9)
    rows[k] = row
  end
  parent:EnableMouseWheel(true)
  return draw, box, function(delta)
    if rows[1]:IsMouseOver(0, (1 - count) * 22, 0, 0) then offset = offset - delta draw() end
  end
end

-- ---------- Kaydedilecek item'ler ----------
local function makePool(parent)
  local f = popup(parent, "DefterdarPool", 296, 496, "Kaydedilecek Item'ler")
  local note = label(f, "GameFontNormalSmall", "Mor item'ler zaten kaydedilir. Buraya ayrıca kaydedilecek yeşil ve mavileri ekle.", RENK.soluk)
  note:SetPoint("TOPLEFT", 16, -42)
  note:SetWidth(264)
  note:SetJustifyH("LEFT")
  f.hintText = "Birden çok ID'yi virgülle ayır"
  f.hint = label(f, "GameFontNormalSmall", f.hintText, RENK.soluk)
  f.hint:SetPoint("BOTTOM", 0, 14)
  f.hint:SetWidth(270)

  local function nameOf(id)
    local pool = DefterdarKarakter.havuz
    if pool[id] == true then pool[id] = C_Item.GetItemNameByID(id) or true end
    return pool[id] ~= true and pool[id] or nil
  end
  local draw, box, wheel
  -- oyunun henuz bilmedigi item'lerin adi sunucudan istenir, birazdan yeniden cizilir
  local function load()
    local missing = false
    for id in pairs(DefterdarKarakter.havuz) do
      if not nameOf(id) then
        missing = true
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
      end
    end
    if missing then C_Timer.After(1.5, function() if f:IsShown() then draw() end end) end
  end

  draw, box, wheel = makeList(f, "Item ID veya Item Link", 16, function()
    local data = {}
    for id in pairs(DefterdarKarakter.havuz) do
      local name = nameOf(id)
      data[#data + 1] = { key = id, name = name or "", text = (name and name .. "  " or "") .. RENK.hexSoluk .. id .. "|r" }
    end
    table.sort(data, function(a, b)
      if a.name ~= b.name then return a.name < b.name end
      return a.key < b.key
    end)
    return data
  end, function(text)
    local ids, bad = {}, {}
    -- item linki ya da Wowhead adresi ; yoksa duz sayilar
    for id in text:gmatch("item[:=](%d+)") do ids[#ids + 1] = tonumber(id) end
    if #ids == 0 then
      for word in text:gmatch("[^%s,;]+") do
        local id = word:match("^%d+$")
        if id then ids[#ids + 1] = tonumber(id) else bad[#bad + 1] = word end
      end
    end
    for k = #ids, 1, -1 do
      if ids[k] == 0 or C_Item.GetItemInfoInstant and not C_Item.GetItemInfoInstant(ids[k]) then
        table.insert(bad, 1, tostring(table.remove(ids, k)))
      end
    end
    for _, id in ipairs(ids) do
      local name = C_Item.GetItemNameByID(id)
      DefterdarKarakter.havuz[id] = name or true
      -- iki listede birden olmasin: son eklenen gecerli
      DefterdarKarakter.yoksay[tostring(id)] = nil
      if name then DefterdarKarakter.yoksay[name:lower()] = nil end
    end
    draw()
    load()
    if #bad > 0 then
      return string.format(T("Bulunamadı: %s"), (table.concat(bad, ", "):sub(1, 60):gsub("|", "||")))
    end
  end, function(id) DefterdarKarakter.havuz[id] = nil end, 240, 14)
  linkBoxes[#linkBoxes + 1] = box
  f:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)

  -- diger officer'lar kendi listesine yapistirsin
  button(f, "Listeyi kopyala", 264, 16, -442, function()
    local ids = {}
    for id in pairs(DefterdarKarakter.havuz) do ids[#ids + 1] = id end
    table.sort(ids)
    if #ids == 0 then return end
    box:SetText(table.concat(ids, ","))
    box:SetFocus()
    box:HighlightText()
    f.hint:SetText(T("Ctrl+C ile kopyala, diğer officer'lar buraya yapıştırsın"))
  end)
  return function()
    f.hint:SetText(T(f.hintText))
    box:SetText("")
    draw()
    load()
    f:Show()
  end
end

local function buildWindow()
  win = CreateFrame("Frame", "DefterdarWindow", UIParent)
  win:SetFrameStrata("DIALOG")
  win:SetToplevel(true)
  win:SetSize(930, 490)
  panel(win, "Defterdar  " .. RENK.hexAlt .. T("Raid Item Geçmişi") .. "|r" .. (demo and "  |cffff5555DEMO|r" or ""))
  local calendar = makeCalendar(win)
  local footer = label(win, "GameFontNormalSmall", "", RENK.soluk)
  footer:SetPoint("BOTTOMLEFT", 14, 10)
  win:SetPoint("CENTER")
  win:SetMovable(true)
  win:EnableMouse(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", win.StopMovingOrSizing)
  if not tContains(UISpecialFrames, "DefterdarWindow") then tinsert(UISpecialFrames, "DefterdarWindow") end

  local search = input(win, "Ara (Karakter Adı veya Item)", 250, 12, -40)
  local syncButton = button(win, "Senkron et", 90, 730, -54, sync)
  syncButton:SetHeight(24)
  syncButton:HookScript("OnEnter", syncTooltip)
  syncButton:HookScript("OnLeave", function() GameTooltip:Hide() end)
  local form = CreateFrame("Frame", "DefterdarForm", win)
  form:SetSize(470, 228)
  panel(form, "")
  form:SetPoint("CENTER")
  form:SetFrameStrata("FULLSCREEN_DIALOG")
  form:EnableMouse(true)
  form:Hide()

  local confirm = CreateFrame("Frame", "DefterdarConfirm", win)
  confirm:SetSize(390, 236)
  confirm:SetPoint("CENTER")
  confirm:SetFrameStrata("FULLSCREEN_DIALOG")
  confirm:EnableMouse(true)
  panel(confirm, "Kaydı sil")
  local info = {}
  for k = 1, 6 do
    info[k] = label(confirm, "GameFontHighlight", "")
    info[k]:SetPoint("TOPLEFT", 20, -44 - (k - 1) * 18)
  end
  -- 2. satir item: uzerine gelince tooltip
  local itemHover = CreateFrame("Frame", nil, confirm)
  itemHover:SetPoint("LEFT", info[2], "LEFT")
  itemHover:SetPoint("RIGHT", info[2], "RIGHT")
  itemHover:SetHeight(18)
  itemHover:EnableMouse(true)
  itemHover:SetScript("OnEnter", function(self) showItem(self, confirm.e) end)
  itemHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local ask = label(confirm, "GameFontNormal", "Bu kayıt silinecek, emin misin?")
  ask:SetPoint("BOTTOM", 0, 48)
  button(confirm, "Evet", 110, 75, -202, function()
    local e = confirm.e
    confirm:Hide()
    e.d = 1
    deleted[#deleted + 1] = e
    change(e)
    print(string.format(T("Defterdar: defterden silindi: %s - [%s]"), e.p, e.n))
  end, RENK.sil, RENK.silUzeri)
  button(confirm, "Hayır", 110, 205, -202, function() confirm:Hide() end)
  confirm:Hide()

  local exp = CreateFrame("Frame", "DefterdarExport", win)
  exp:SetSize(620, 410)
  exp:SetPoint("CENTER")
  exp:SetFrameStrata("FULLSCREEN_DIALOG")
  exp:EnableMouse(true)
  panel(exp, "Dışa aktar")
  label(exp, "GameFontNormalSmall", "Ctrl+C ile kopyala (Ctrl+A hepsini seçer)", RENK.soluk):SetPoint("TOPLEFT", 14, -90)
  local from = input(exp, "Başlangıç", 140, 14, -40)
  local to = input(exp, "Bitiş", 140, 164, -40)
  local found = label(exp, "GameFontNormalSmall", "", RENK.soluk)
  found:SetPoint("TOPRIGHT", -14, -90)
  local scroll = CreateFrame("ScrollFrame", nil, exp, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 14, -110)
  scroll:SetPoint("BOTTOMRIGHT", -34, 14)
  local out = CreateFrame("EditBox", nil, scroll)
  out:SetMultiLine(true)
  out:SetWidth(2000)   -- satir alta kayarsa sutun ayraci kaybolabiliyor
  out:SetFontObject("GameFontHighlightSmall")
  out:SetAutoFocus(false)
  out:SetScript("OnEscapePressed", function() exp:Hide() end)
  scroll:SetScrollChild(out)
  exp:Hide()
  local rows, offset, selected, list = {}, 0, nil, {}
  local player, item, day, raid, lead, raidMenu, setTag

  -- sutunlar: baslik, x, genislik
  local COLS = { { "Karakter", 8, 140 }, { "Item", 154, 200 }, { "Raid", 360, 128 },
    { "Tarih", 494, 106 }, { "Tür", 606, 36 }, { "Raid Lideri", 648, 126 } }
  local showPlayer = makeSummary(win)

  local function cell(parent, col, y, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetPoint("LEFT", parent, "TOPLEFT", col[2], y)
    fs:SetWidth(col[3])
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
  end

  local header = CreateFrame("Frame", nil, win)
  header:SetSize(906, 22)
  header:SetPoint("TOPLEFT", 12, -132)
  fill(header, RENK.baslik)
  -- basliga tiklayinca siralar, tekrar tiklayinca ters cevirir
  local KEYS = { "p", "n", "r", "t", "k", "l" }
  local sortCol, sortDesc, heads = 4, true, {}
  local arrow = header:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\AddOns\\Defterdar\\arrow")
  arrow:SetSize(11, 11)
  arrow:SetVertexColor(unpack(RENK.vurgu))
  local function drawHeads()
    for c, fs in ipairs(heads) do
      local on = c == sortCol
      fs:SetText(T(COLS[c][1]))
      fs:SetTextColor(unpack(on and RENK.vurgu or RENK.soluk))
      if on then
        arrow:ClearAllPoints()
        arrow:SetPoint("LEFT", fs, "LEFT", fs:GetStringWidth() + 4, 0)
        -- ayni resim: artan siralamada dikey cevrilir
        if sortDesc then arrow:SetTexCoord(0, 1, 0, 1) else arrow:SetTexCoord(0, 1, 1, 0) end
      end
    end
  end
  for c, col in ipairs(COLS) do
    heads[c] = cell(header, col, -11, "GameFontNormalSmall")
    local hit = CreateFrame("Button", nil, header)
    hit:SetPoint("LEFT", col[2], 0)
    hit:SetSize(col[3], 22)
    hit.sort = c
    hit:SetScript("OnClick", function()
      if sortCol == c then sortDesc = not sortDesc else sortCol, sortDesc = c, KEYS[c] == "t" end
      offset = 0
      drawHeads()
      refresh()
    end)
  end
  drawHeads()
  local function before(a, b)
    local key = KEYS[sortCol]
    local x, y = a[key] or "-", b[key] or "-"
    if key ~= "t" then x, y = x:lower(), y:lower() end
    if x ~= y then
      if sortDesc then return x > y end
      return x < y
    end
    if a.t ~= b.t then return a.t > b.t end
    return a.uid < b.uid
  end

  for k = 1, SATIR do
    local row = CreateFrame("Frame", nil, win)
    row:SetSize(906, 22)
    row:SetPoint("TOPLEFT", 12, -156 - (k - 1) * 22)
    fill(row, { RENK.satir[1], RENK.satir[2], RENK.satir[3], k % 2 == 0 and 0.015 or 0.045 })
    local glow = row:CreateTexture(nil, "BORDER")
    glow:SetAllPoints()
    glow:SetColorTexture(unpack(RENK.parla))
    glow:Hide()
    -- OnUpdate: fare satirdaki butonlarin ustundeyken de satir parlasin
    row:SetScript("OnUpdate", function(self)
      glow:SetShown(self:IsMouseOver() and not covered())
    end)
    row.cells = {}
    for c, col in ipairs(COLS) do row.cells[c] = cell(row, col, -11, "GameFontHighlightSmall") end

    -- karakter adina tiklayinca oyuncu ozeti
    local who = CreateFrame("Button", nil, row)
    who:SetPoint("LEFT", row, "LEFT", COLS[1][2], 0)
    who:SetSize(COLS[1][3], 22)
    who:SetScript("OnClick", function() showPlayer(row.e.p) end)
    who:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
      GameTooltip:AddLine(T("Tıkla: oyuncu özeti"))
      GameTooltip:Show()
    end)
    who:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- tur hucresi: tikladikca - > MS > OS > DE
    row.tag = button(row, "-", 34, COLS[5][2] - 6, 0, function()
      local e = row.e
      local n = 0   -- etiketsiz kayit ilk tiklamada SR olur
      for k, v in ipairs(TURLER) do if v == e.k then n = k end end
      e.k = TURLER[n % #TURLER + 1]
      change(e)
    end)

    row:EnableMouse(true)
    -- tooltip alani sadece item adinin ustu
    row.hover = CreateFrame("Frame", nil, row)
    row.hover:SetPoint("LEFT", row, "LEFT", COLS[2][2], 0)
    row.hover:SetSize(COLS[2][3], 22)
    row.hover:EnableMouse(true)
    row.hover:SetScript("OnEnter", function(self) showItem(self, row.e) end)
    row.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- tarihin ustune gelince son degisiklik
    row.when = CreateFrame("Frame", nil, row)
    row.when:SetPoint("LEFT", row, "LEFT", COLS[4][2], 0)
    row.when:SetSize(COLS[4][3], 22)
    row.when:EnableMouse(true)
    row.when:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
      GameTooltip:AddLine(T("Son değiştiren: ") .. (row.e.b or "-"))
      GameTooltip:AddLine(date("%d.%m.%Y %H:%M", row.e.u), 1, 1, 1)
      GameTooltip:Show()
    end)
    row.when:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button(row, "Değiştir", 76, 780, 0, function()
      confirm:Hide()
      selected = row.e
      player:SetText(selected.p)
      item:SetText(selected.n)
      day:SetText(date("%d.%m.%Y", selected.t))
      day:SetEnabled(false)
      raidMenu:Hide()
      form.title:SetText(T("Kaydı düzenle") .. "   " .. RENK.hexSoluk .. T("son değiştiren: ") .. (selected.b or "-") .. "|r")
      raid:SetText(selected.r or "-")
      lead:SetText(selected.l or "-")
      setTag(selected.k or "-")
      form:Show()
    end)
    row.del = button(row, "Sil", 44, 860, 0, function()
      local e = row.e
      form:Hide()
      confirm.e = e
      local function line(name, value) return RENK.hexSoluk .. T(name) .. ":|r  " .. value end
      local lines = { line("Karakter", painted(e.p)), line("Item", row.cells[2]:GetText() or e.n),
        line("Raid", e.r or "-"), line("Tarih", date("%d.%m.%Y %H:%M", e.t)),
        line("Raid Lideri", e.l or "-"), line("Tür", e.k or "-") }
      for k, text in ipairs(lines) do info[k]:SetText(text) end
      confirm:Show()
    end, RENK.buton, RENK.sil)
    rows[k] = row
  end

  player = input(form, "Karakter Adı-Soyadı", 120, 12, -40)
  item = input(form, "Item Adı / ID", 180, 146, -40)
  day = input(form, "Tarih (yeni kayıt)", 112, 346, -40)
  calendar(day)
  label(form, "GameFontNormalSmall", "Raid", RENK.soluk):SetPoint("TOPLEFT", 12, -90)
  raidMenu = CreateFrame("Frame", nil, form)
  raidMenu:SetSize(250, #RAIDLER * 21)
  raidMenu:SetPoint("TOPLEFT", 12, -130)
  raidMenu:SetFrameStrata("TOOLTIP")
  raidMenu:EnableMouse(true)
  fill(raidMenu, RENK.baslik)
  overlays[#overlays + 1] = raidMenu
  raidMenu:Hide()
  raid = button(form, "", 250, 12, -104, function() raidMenu:SetShown(not raidMenu:IsShown()) end, RENK.kutu)
  raid:SetHeight(24)
  border(raid, RENK.cizgi)
  label(raid, "GameFontNormalSmall", "v", RENK.soluk):SetPoint("RIGHT", -8, 0)
  for k, name in ipairs(RAIDLER) do
    button(raidMenu, name, 250, 0, -(k - 1) * 21, function()
      raid:SetText(name)
      raidMenu:Hide()
    end)
  end
  form:SetScript("OnHide", function() raidMenu:Hide() end)
  lead = input(form, "Raid Lideri", 182, 276, -90)

  label(form, "GameFontNormalSmall", "Tür", RENK.soluk):SetPoint("TOPLEFT", 12, -138)
  local formTag, tagButtons = "-", {}
  local tagWarning = label(form, "GameFontNormalSmall", "Tür seçmelisin", { 1, 0.35, 0.35 })
  tagWarning:SetPoint("TOPLEFT", 270, -158)
  setTag = function(tag)
    formTag = tag
    tagWarning:Hide()
    for k, b in ipairs(tagButtons) do
      b:SetText(TURLER[k] == tag and (RENK.hexVurgu .. "[ " .. TURLER[k] .. " ]|r") or TURLER[k])
    end
  end
  for k, tag in ipairs(TURLER) do
    tagButtons[k] = button(form, tag, 56, 12 + (k - 1) * 62, -153, function() setTag(tag) end)
  end

  local addButton = button(win, "+ Kayıt Ekle", 90, 632, -54, function()
    confirm:Hide()
    selected = nil
    for _, box in ipairs({ player, item, day, raid, lead }) do box:SetText("") end
    day:SetText(date("%d.%m.%Y"))
    day:SetEnabled(true)
    raidMenu:Hide()
    setTag("-")
    form.title:SetText(T("Kayıt Ekle"))
    form:Show()
    player:SetFocus()
  end)
  addButton:SetHeight(24)

  -- Item kutusu seciliyken shift+tik ile item linki kutuya gelir
  linkBoxes[#linkBoxes + 1] = item
  local function insert(link)
    for _, box in ipairs(linkBoxes) do
      if link and box:HasFocus() then box:SetText(link) end
    end
  end
  if not linkHooked then
    linkHooked = true
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
      hooksecurefunc(ChatFrameUtil, "InsertLink", insert)
    elseif ChatEdit_InsertLink then
      hooksecurefunc("ChatEdit_InsertLink", insert)
    end
  end

  -- Tab sonraki kutuya, Shift+Tab onceki kutuya gecer
  local order = { player, item, day, lead }
  for k, box in ipairs(order) do
    box:SetScript("OnTabPressed", function()
      local step = IsShiftKeyDown() and -1 or 1
      local n = k
      repeat n = (n - 1 + step) % #order + 1 until order[n]:IsEnabled()
      order[n]:SetFocus()
    end)
  end

  local function field(box)
    local v = strtrim(box:GetText() or ""):gsub("\t", " ")
    return v ~= "" and v or "-"
  end

  local function readForm()
    local p, text = strtrim(player:GetText()), strtrim(item:GetText())
    if p == "" or text == "" or (p .. text):find("\t") then
      print(T("Defterdar: oyuncu ve item gerekli"))
      return
    end
    local id = tonumber(text:match("item:(%d+)") or text:match("^%d+$"))
    local name = text:match("%[(.-)%]") or (id and C_Item.GetItemNameByID(id)) or text
    return p, id or 0, name
  end

  button(form, "Kaydet", 110, 120, -192, function()
    local p, id, name = readForm()
    if not p then return end
    if formTag == "-" then tagWarning:Show() return end
    if selected then
      if selected.d == 1 then return end
      if name ~= selected.n or id > 0 then selected.i, selected.n = id, name end
      selected.p, selected.r, selected.l, selected.k = p, field(raid), field(lead), formTag
      change(selected)
    else
      local d, m, y = day:GetText():match("^(%d+)%.(%d+)%.(%d+)$")
      local t = GetServerTime()
      -- bugun disindaki tarihlerde saat 21:00 yazilir
      if d and day:GetText() ~= date("%d.%m.%Y") then
        t = time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 21 })
      end
      create(t, id, p, name, 1, field(raid), field(lead), formTag)
    end
    form:Hide()
  end)
  button(form, "Vazgeç", 110, 240, -192, function() form:Hide() end)

  -- ---------- filtreler: raid ve tarih ----------
  local raidFilter
  local missingOnly = false
  local fFrom = input(win, "Başlangıç", 140, 244, -84)
  local fTo = input(win, "Bitiş", 140, 396, -84)
  label(win, "GameFontNormalSmall", "Raid", RENK.soluk):SetPoint("TOPLEFT", 12, -84)
  local menu = CreateFrame("Frame", nil, win)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetPoint("TOPLEFT", 12, -124)
  menu:EnableMouse(true)
  fill(menu, RENK.baslik)
  overlays[#overlays + 1] = menu
  menu:Hide()
  local raidButton
  local options = {}

  local function filtered()
    offset = 0
    refresh()
  end

  local function choose(name)
    raidFilter = name
    raidButton:SetText(T(name or "Tüm Raidler"))
    menu:Hide()
    filtered()
  end

  raidButton = button(win, "Tüm Raidler", 218, 12, -100, function()
    if menu:IsShown() then menu:Hide() return end
    local names = { "Tüm Raidler" }
    for _, name in ipairs(RAIDLER) do names[#names + 1] = name end
    for k = 1, math.max(#names, #options) do
      local option = options[k]
      if not option then
        option = button(menu, "", 218, 0, -(k - 1) * 21, function(self) choose(self.raid) end)
        options[k] = option
      end
      option:SetShown(names[k] ~= nil)
      option.raid = k > 1 and names[k] or nil
      option:SetText(T(names[k] or ""))
    end
    menu:SetSize(218, #names * 21)
    menu:Show()
  end)

  for _, box in ipairs({ fFrom, fTo }) do
    box:SetScript("OnTextChanged", filtered)
    calendar(box, filtered)
  end
  fFrom:SetScript("OnTabPressed", function() fTo:SetFocus() end)
  fTo:SetScript("OnTabPressed", function() fFrom:SetFocus() end)

  button(win, "Temizle", 62, 548, -100, function()
    search:SetText("")
    fFrom:SetText("")
    fTo:SetText("")
    missingOnly = false
    choose(nil)
  end)

  -- turu secilmemis kayitlar; isaretlenen satir filtre kapanana kadar listede kalir
  local kept, missing = {}, 0
  local missButton = button(win, "", 96, 616, -100, function()
    missingOnly = not missingOnly
    kept = {}
    filtered()
  end)
  local srButton = button(win, "Soft Reserve Import", 118, 718, -100, function()
    form:Hide()
    confirm:Hide()
    openSR()
  end)
  button(win, "Parti Davet", 76, 842, -100, openKura)

  refresh = function()
    local first, last = day8(fFrom), day8(fTo)
    local function matches(e)
      if missingOnly and not kept[e] then return false end
      if raidFilter and e.r ~= raidFilter then return false end
      local when = tonumber(nightOf(e.t))
      -- yarim yazilmis tarih (false) filtre uygulamaz
      return (not first or when >= first) and (not last or when <= last)
    end
    local q = strtrim(search:GetText()):lower()
    list, missing = {}, 0
    for _, e in ipairs(book()) do
      if e.d == 0 and (e.k or "-") == "-" then
        missing = missing + 1
        if missingOnly then kept[e] = true end
      end
      if e.d == 0 and e.k ~= "LP" and matches(e) and (e.p:lower():find(q, 1, true) or e.n:lower():find(q, 1, true)) then list[#list + 1] = e end
    end
    table.sort(list, before)
    offset = math.max(0, math.min(offset, #list - SATIR))
    for k, row in ipairs(rows) do
      local e = list[k + offset]
      row.e = e
      row:SetShown(e ~= nil)
      if e then
        local values = { painted(e.p), colored(e), e.r or "-", date("%d.%m.%Y %H:%M", e.t), "", e.l or "-" }
        for c, value in ipairs(values) do row.cells[c]:SetText(value) end
        row.tag:SetText(e.k or "-")
        row.hover:SetWidth(math.min(row.cells[2]:GetStringWidth() or 200, 200))
      end
    end
  end

  -- source: nil ise ana liste ; yoksa raid ozeti ya da kaybedenler
  local source
  local function export()
    local function clean(v) return (tostring(v or "-"):gsub("[\t\r\n]", " ")) end
    local first, last = day8(from), day8(to)
    local lines = {}
    if first == false or last == false then
      found:SetText(T("Tarih gg.aa.yyyy şeklinde olmalı"))
    else
      -- arama kutusuna ve tarih araligina uyan kayitlar (iki gun de dahil)
      for _, e in ipairs(source or list) do
        local when = tonumber(nightOf(e.t))
        if (not first or when >= first) and (not last or when <= last) then
          local cols = { clean(e.p), clean(e.n), clean(e.r), date("%d.%m.%Y %H:%M", e.t), clean(e.l), clean(e.k or e.w and "SR") }
          -- kaybedenler: ayni sutunlar, sonuna roll ve kazanan
          if e.w then
            cols[7] = e.b > 0 and e.v .. "+" .. e.b or tostring(e.v)
            cols[8] = clean(e.w)
            cols[9] = e.g and "+" .. PUAN or "-"
          end
          lines[#lines + 1] = table.concat(cols, "\t")
        end
      end
      found:SetText(string.format(T("%d Kayıt"), #lines))
    end
    out:SetText(table.concat(lines, "\n"))
    out:SetFocus()
    out:HighlightText()
  end

  -- tarih yazarken imlec kutuda kalsin
  local function typed(box, user)
    if not user then return end
    export()
    box:SetFocus()
  end
  from:SetScript("OnTextChanged", typed)
  to:SetScript("OnTextChanged", typed)
  from:SetScript("OnTabPressed", function() to:SetFocus() end)
  to:SetScript("OnTabPressed", function() from:SetFocus() end)
  calendar(from, export)
  calendar(to, export)

  local function range(days)
    from:SetText(days and date("%d.%m.%Y", GetServerTime() - days * 86400) or "")
    to:SetText(days and date("%d.%m.%Y") or "")
    export()
  end
  button(exp, "Son 5 gün", 90, 416, -55, function() range(4) end)
  button(exp, "Son 3 gün", 90, 320, -55, function() range(2) end)
  button(exp, "Tümü", 90, 512, -55, function() range(nil) end)

  local exportButton = button(win, "Excel", 90, 828, -54, function()
    form:Hide()
    confirm:Hide()
    source = nil
    exp:Show()
    exp.title:SetText(T("Dışa aktar"))
    export()
  end)
  exportButton:SetHeight(24)

  local function exportFrom(rows, title)
    source = rows
    from:SetText("")
    to:SetText("")
    exp:Show()
    exp.title:SetText(title)
    export()
  end
  local showLosses = makeLosses(win, function(rows) exportFrom(rows, T("SR Kaybedenler")) end)
  local lossButton = button(win, "Kaybedenler", 84, 390, -54, function()
    form:Hide()
    confirm:Hide()
    exp:Hide()
    showLosses(list)
  end)
  lossButton:SetHeight(24)
  win.showPending = function()
    local pending = false
    for _, one in ipairs(lossesOf(book())) do
      if one.e.d == 0 and not one.g then pending = true end
    end
    lossButton:SetText(pending and "|cffffaa33" .. T("Kaybedenler") .. "|r" or T("Kaybedenler"))
  end
  local showRaids = makeRaids(win, function(one)
    exportFrom(one.records, date("%d.%m.%Y", one.night) .. "  " .. one.r .. "  " .. one.l)
  end)
  local raidsButton = button(win, "Raid Özeti", 74, 478, -54, function()
    form:Hide()
    confirm:Hide()
    exp:Hide()
    showRaids()
  end)
  raidsButton:SetHeight(24)
  local showPoints = makePoints(win)
  local pointsButton = button(win, "Loot Puanı", 72, 556, -54, function()
    form:Hide()
    confirm:Hide()
    exp:Hide()
    showPoints()
  end)
  pointsButton:SetHeight(24)

  -- loot kaydini ac / kapat
  recordButton = button(win, recordState(), 110, 274, -54, toggleRecording)
  recordButton:SetHeight(24)

  -- ---------- Ayarlar ----------
  local opts = CreateFrame("Frame", "DefterdarOptions", win)
  opts:SetSize(590, 624)
  opts:SetPoint("CENTER")
  opts:SetFrameStrata("FULLSCREEN_DIALOG")
  opts:EnableMouse(true)
  panel(opts, "Ayarlar")
  opts:Hide()
  local function onOff(v) return v and ("|cff55dd55" .. T("Açık") .. "|r") or ("|cffff5555" .. T("Kapalı") .. "|r") end
  local function row(text, y)
    label(opts, "GameFontHighlight", text):SetPoint("TOPLEFT", 16, y - 5)
  end
  local mapButton, tipButton
  row("Minimap Butonu", -48)
  mapButton = button(opts, "", 90, 474, -48, function()
    DefterdarAyar.minimap = not DefterdarAyar.minimap
    mini:SetShown(DefterdarAyar.minimap)
    mapButton:SetText(onOff(DefterdarAyar.minimap))
  end)
  row("Item Tooltip'inde daha önce alanları göster", -82)
  tipButton = button(opts, "", 90, 474, -82, function()
    DefterdarAyar.tooltip = not DefterdarAyar.tooltip
    tipButton:SetText(onOff(DefterdarAyar.tooltip))
  end)
  row("Item Tooltip'inde gösterilecek kayıt sayısı", -116)
  local amount = label(opts, "GameFontHighlight", "")
  amount:SetPoint("TOP", opts, "TOPLEFT", 519, -121)
  local function step(delta)
    DefterdarAyar.adet = math.max(1, math.min(20, DefterdarAyar.adet + delta))
    amount:SetText(DefterdarAyar.adet)
  end
  button(opts, "-", 26, 474, -116, function() step(-1) end)
  button(opts, "+", 26, 538, -116, function() step(1) end)
  opts.hintText = "Minimap butonu kapalıyken /defterdar ile açabilirsin."
  opts.hint = label(opts, "GameFontNormalSmall", opts.hintText, RENK.soluk)
  opts.hint:SetPoint("BOTTOM", 0, 14)
  local askButton
  row("Loot düşünce tür sor (SR, MS, OS, DE)", -150)
  askButton = button(opts, "", 90, 474, -150, function()
    DefterdarAyar.sor = not DefterdarAyar.sor
    askButton:SetText(onOff(DefterdarAyar.sor))
  end)
  row("Dil", -184)
  local langMenu = CreateFrame("Frame", nil, opts)
  langMenu:SetSize(90, 42)
  langMenu:SetPoint("TOPLEFT", 474, -206)
  langMenu:SetFrameStrata("TOOLTIP")
  langMenu:EnableMouse(true)
  fill(langMenu, RENK.baslik)
  overlays[#overlays + 1] = langMenu
  langMenu:Hide()
  local langButton = button(opts, DefterdarAyar.dil == "en" and "English" or "Türkçe", 90, 474, -184, function()
    langMenu:SetShown(not langMenu:IsShown())
  end)
  for k, choice in ipairs({ { "tr", "Türkçe" }, { "en", "English" } }) do
    button(langMenu, choice[2], 90, 0, -(k - 1) * 21, function()
      langMenu:Hide()
      setLanguage(choice[1])
    end)
  end
  opts:SetScript("OnHide", function() langMenu:Hide() end)
  row("Tema", -218)
  button(opts, DefterdarAyar.tema == "modern" and "Modern" or "Klasik", 90, 474, -218, function()
    setTheme(DefterdarAyar.tema == "modern" and "klasik" or "modern")
  end)

  local sayButton
  row("SR'li itemleri otomatik duyur (Raid Lideriyken)", -252)
  sayButton = button(opts, "", 90, 474, -252, function()
    DefterdarAyar.duyur = not DefterdarAyar.duyur
    sayButton:SetText(onOff(DefterdarAyar.duyur))
  end)

  row("Roll süresi (saniye)", -286)
  local seconds = label(opts, "GameFontHighlight", "")
  seconds:SetPoint("TOP", opts, "TOPLEFT", 519, -291)
  local function stepTime(delta)
    DefterdarAyar.sure = math.max(0, math.min(60, DefterdarAyar.sure + delta))
    seconds:SetText(DefterdarAyar.sure > 0 and DefterdarAyar.sure or T("Süresiz"))
  end
  button(opts, "-", 26, 460, -286, function() stepTime(-5) end)
  button(opts, "+", 26, 552, -286, function() stepTime(5) end)

  local raidButton
  row("Raide girince loot kaydını sor", -320)
  raidButton = button(opts, "", 90, 474, -320, function()
    DefterdarAyar.raidSor = not DefterdarAyar.raidSor
    raidButton:SetText(onOff(DefterdarAyar.raidSor))
    gate.check()
  end)

  local drawLeaders, _, wheelLeaders = makeList(opts, "Raid Liderleri (Karakter Adı ve Soyadı)", 16, function()
    local data = {}
    for name in pairs(LIDERLER) do 
      data[#data + 1] = { key = name, text = name }
      local why = blocked(name)
      if why then
        data[#data].text = "|cffff5555" .. name .. T(why == "rank" and "  (rütbe yetersiz)" or "  (guild'de yok)") .. "|r"
      end
    end
    table.sort(data, function(a, b) return a.key < b.key end)
    return data
  end, function(name)
    local problem = addLeader(name)
    if not problem then sync() end
    return problem
  end, function(name) LIDERLER[name] = nil end, -34)

  local drawIgnored, ignoreBox, wheelIgnored = makeList(opts, "Yoksayılan Item (ID veya Item Link)", 300, function()
    local data = {}
    for key, text in pairs(DefterdarKarakter.yoksay) do data[#data + 1] = { key = key, text = text } end
    table.sort(data, function(a, b) return a.text < b.text end)
    return data
  end, function(text)
    local id = text:match("item:(%d+)") or text:match("^%d+$")
    local name = text:match("%[(.-)%]") or (id and C_Item.GetItemNameByID(tonumber(id))) or text
    DefterdarKarakter.yoksay[id or name:lower()] = name
    if id then DefterdarKarakter.havuz[tonumber(id)] = nil end
  end, function(key) DefterdarKarakter.yoksay[key] = nil end, -34)
  linkBoxes[#linkBoxes + 1] = ignoreBox
  opts:SetScript("OnMouseWheel", function(_, delta)
    wheelLeaders(delta)
    wheelIgnored(delta)
  end)

  local showBackup, showPool = makeBackup(win), makePool(win)
  button(opts, "Kaydedilecek Item'ler", 206, 16, -566, function()
    opts:Hide()
    showPool()
  end)
  button(opts, demo and "Demoyu kapat" or "Demo modu", 130, 444, -566, function() toggleDemo() end)
  button(opts, "Yedek Al / Yedekten Yükle", 206, 230, -566, function()
    if demo then print(T("Defterdar: demo açıkken yedek alınamaz, önce demoyu kapat")) return end
    opts:Hide()
    showBackup()
  end)

  openSettings = function()
    if opts:IsShown() then opts:Hide() return end
    form:Hide()
    confirm:Hide()
    exp:Hide()
    opts.hint:SetText(T(opts.hintText))
    drawLeaders()
    drawIgnored()
    mapButton:SetText(onOff(DefterdarAyar.minimap))
    tipButton:SetText(onOff(DefterdarAyar.tooltip))
    askButton:SetText(onOff(DefterdarAyar.sor))
    sayButton:SetText(onOff(DefterdarAyar.duyur))
    raidButton:SetText(onOff(DefterdarAyar.raidSor))
    stepTime(0)
    step(0)
    opts:Show()
  end
  local gear = button(win, "", 22, 0, 0, openSettings, RENK.baslik)
  -- disli simgesi, kapatma tusunun solunda
  gear:ClearAllPoints()
  gear:SetPoint("TOPRIGHT", -34, -5)
  local cog = gear:CreateTexture(nil, "ARTWORK")
  cog:SetTexture("Interface\\Buttons\\UI-OptionsButton")
  cog:SetSize(14, 14)
  cog:SetPoint("CENTER")

  local undoButton = button(win, "", 300, 618, -466, function()
    local e = table.remove(deleted)
    e.d = 0
    change(e)
  end)

  local empty = label(win, "GameFontNormal", "", RENK.soluk)
  empty:SetPoint("CENTER", 0, -40)

  local draw = refresh
  refresh = function()
    draw()
    win.showPending()
    local any = false
    for _, e in ipairs(book()) do any = any or (e.d == 0 and e.k ~= "LP") end
    empty:SetShown(#list == 0)
    empty:SetText(T(any and "Bu filtrelere uyan kayıt yok" or "Veri yok"))
    -- yesil: gecerli bir liste yuklu
    srButton:SetText(srActive() and "|cff55dd55Soft Reserve Import|r" or "Soft Reserve Import")
    missButton:SetShown(missing > 0 or missingOnly)
    missButton:SetText(missingOnly and T("Tümünü göster") or "|cffffaa33" .. string.format(T("Türsüz: %d"), missing) .. "|r")
    -- senkronla geri gelmis kayit icin "geri al" gosterme
    while deleted[1] and deleted[#deleted].d == 0 do table.remove(deleted) end
    local gone = deleted[#deleted]
    undoButton:SetShown(gone ~= nil)
    if gone then undoButton:SetText(string.format(T("Geri al: %s - %s"), gone.p, gone.n)) end
    footer:SetText(string.format(T("%d Kayıt"), #list) ..
      (#list > SATIR and string.format(T("  |  %d-%d arası"), offset + 1, offset + SATIR) or ""))
  end

  search:SetScript("OnTextChanged", function() offset = 0 refresh() end)
  win:EnableMouseWheel(true)
  win:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 refresh() end)
  win:Hide()
end

-- Item tooltip'ine bu item'i kimlerin aldigini ekle
local function onTooltip(tooltip, data)
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local id = data and data.id
  if not id or (issecretvalue and issecretvalue(id)) then return end
  local _, count, names = reservers(id)
  if #names > 0 then
    tooltip:AddLine(" ")
    tooltip:AddLine("Defterdar - SR (" .. count .. ")")
    for _, line in ipairs(names) do tooltip:AddLine(line, 1, 1, 1) end
  end
  if not DefterdarAyar.tooltip then return end
  local found = {}
  for _, e in ipairs(book()) do
    if e.i == id and e.d == 0 then found[#found + 1] = e end
  end
  if #found == 0 then return end
  table.sort(found, function(a, b) return a.t > b.t end)
  tooltip:AddLine(" ")
  tooltip:AddLine("Defterdar - " .. T("alanlar") .. " (" .. #found .. ")")
  for k = 1, math.min(#found, DefterdarAyar.adet) do
    local tag = found[k].k and found[k].k ~= "-" and ("  " .. found[k].k) or ""
    tooltip:AddDoubleLine(painted(found[k].p), date("%d.%m.%Y", found[k].t) .. tag, 1, 1, 1, 0.7, 0.7, 0.7)
  end
end

local function toggleWindow()
  if not win then buildWindow() end
  win:SetShown(not win:IsShown())
  refresh()
end

-- dil ya da tema degisince pencereler bastan kurulur (reload gerekmez)
local function rebuild(quiet)
  local point, _, relative, x, y = win:GetPoint()
  win:Hide()
  win, refresh, recordButton = nil, nil, nil
  if askFrame then
    askFrame:Hide()
    askFrame = nil
  end
  if dropFrame then
    dropFrame:Hide()
    dropFrame = nil
  end
  if giveFrame then giveFrame:Hide() end
  if restartFrame then restartFrame:Hide() end
  rollFrame, giveFrame, restartFrame = nil, nil, nil
  gate.rebuild()
  srWindow = nil
  if kuraFrame then
    kuraFrame:Hide()
    kuraFrame = nil
  end
  wipe(linkBoxes)
  wipe(overlays)
  toggleWindow()
  if point then
    win:ClearAllPoints()
    win:SetPoint(point, UIParent, relative, x, y)
  end
  drawDrops()
  drawRolls()
  if not quiet then openSettings() end
end

setLanguage = function(language)
  if (DefterdarAyar.dil or "tr") == language then return end
  DefterdarAyar.dil = language
  rebuild()
end

setTheme = function(name)
  DefterdarAyar.tema = name
  RENK = TEMALAR[name]
  rebuild()
end

-- ---------- Demo modu ----------
-- grup ve kayitlar uydurma ; roll'lar gercek kodun icinden gecer
local function demoLink(id, name)
  return "|cffa335ee|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r"
end

demoRolls = function(names)
  local mine, who = roll, {}
  if names and #names < 2 then return end
  if names then
    for _, name in ipairs(names) do who[#who + 1] = name end
    if not mine.tie then who[#who + 1] = "Selka Dunmarrow" end   -- SR'i yok: gecersiz roll ornegi
  else
    for name in pairs(demo.group) do
      if math.random(2) == 1 then who[#who + 1] = name end
    end
  end
  for _, name in ipairs(who) do
    -- kendi roll'unu oyuncu /roll ile atar
    if name ~= me() then
      C_Timer.After(1 + math.random() * 7, function()
        if demo and roll == mine then
          onRoll(string.format(RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)", name, math.random(100), 1, 100))
        end
      end)
    end
  end
end

local function resetDrops()
  if gate.mats then gate.mats:Hide() end
  if giveFrame then giveFrame:Hide() end
  if restartFrame then restartFrame:Hide() end
  if dropFrame then dropFrame:Hide() end
  dismissed = false
  wipe(drops) wipe(takenAt) wipe(announcedAt) wipe(lastStage) wipe(given) wipe(askList)
  roll = nil
  drawRolls()
  drawAsk()
end

local function demoDrops()
  resetDrops()
  addDrop(demoLink(17068, "Deathbringer"), 2)
  addDrop(demoLink(17078, "Sapphiron Drape"), 1)
  addDrop(demoLink(18205, "Eskhandar's Collar"), 1)
  drawDrops()
  announceNext()
end

local function startDemo()
  local now, my = GetServerTime(), me()
  local group = { ["Tovik Ashmere"] = "WARRIOR", ["Rulf Stonewick"] = "WARRIOR", ["Brannoc Vale"] = "PALADIN",
    ["Selka Dunmarrow"] = "ROGUE", ["Oswin Thorne"] = "MAGE", ["Ilsa Greywater"] = "DRUID", ["Dargan Pike"] = "HUNTER",
    ["Vessa Karn"] = "WARLOCK", ["Maren Estwick"] = "PRIEST" }
  group[my] = classToken((select(2, UnitClass("player")))) or "WARRIOR"
  local sr = { t = now, names = {}, classes = {}, items = {}, hard = {}, players = 0, count = 0 }
  for id, names in pairs({ [17068] = { "Tovik Ashmere", "Rulf Stonewick", "Brannoc Vale", "Dargan Pike", my },
    [17078] = { "Oswin Thorne", "Vessa Karn", "Maren Estwick" } }) do
    sr.items[id] = {}
    for _, name in ipairs(names) do
      local key = nameKey(name)
      sr.names[key], sr.classes[key], sr.items[id][key] = name, group[name], true
      sr.players, sr.count = sr.players + 1, sr.count + 1
    end
  end
  local records = {}
  -- s: "%d" yerine puanin verildigi zaman
  local function add(weeks, minutes, player, id, name, tag, losers)
    local t = now - weeks * 7 * 86400 - minutes * 60
    records[#records + 1] = { uid = "demo-" .. #records, t = t, u = t, d = 0, m = 0, i = id, op = player, p = player,
      n = name, r = "Onyxia's Lair", l = my, k = tag, b = my, s = losers and losers:gsub("@", "@" .. t + 60) }
  end
  add(2, 9, "Rulf Stonewick", 16963, "Helm of Wrath", "SR", "Tovik Ashmere=41@")
  add(2, 6, "Ilsa Greywater", 17064, "Shard of the Scale", "MS")
  add(2, 3, "Oswin Thorne", 16914, "Netherwind Crown", "MS")
  add(1, 9, "Selka Dunmarrow", 17075, "Vis'kag the Bloodletter", "SR", "Tovik Ashmere=55+5@;Brannoc Vale=38@;Rulf Stonewick=29@")
  add(1, 6, "Dargan Pike", 16939, "Dragonstalker's Helm", "SR")
  add(1, 3, "Maren Estwick", 17067, "Ancient Cornerstone Grimoire", "OS")
  add(0, 3, "Ilsa Greywater", 16900, "Stormrage Cover", "OS")
  add(0, 2, "Vessa Karn", 18813, "Ring of Binding", "SR", "Oswin Thorne=72;Maren Estwick=15")
  local old = {}
  for k, e in ipairs(deleted) do old[k] = e end
  wipe(deleted)
  demo = { group = group, sr = sr, records = records, raid = "Onyxia's Lair", deleted = old }
end

-- pencereler bastan kurulur: acik kalan form demo kaydini gercek deftere tasimasin
local function redraw()
  classAt = nil
  dropFrame, rollFrame = nil, nil
  if not win then return end
  local shown = win:IsShown()
  rebuild(true)
  win:SetShown(shown)
end

stopDemo = function()
  if not demo then return end
  resetDrops()
  wipe(deleted)
  for k, e in ipairs(demo.deleted) do deleted[k] = e end
  demo = nil
  redraw()
  print(T("Defterdar: demo kapandı, kendi kayıtların geri geldi"))
  sync()
end

toggleDemo = function()
  if demo then stopDemo() return end
  if IsInRaid() then print(T("Defterdar: demo raid grubundayken açılamaz")) return end
  resetDrops()
  startDemo()
  redraw()
  if win then win:Hide() end   -- ana pencere loot penceresini ortmesin
  demoDrops()
  print(T("Defterdar: DEMO AÇIK - her şey uydurma, kimseye gitmez. SR'a bas, istersen /roll ile katıl"))
  print(T("Defterdar: kayıtları, kaybedenleri ve puanları görmek için: /dd"))
  print(T("Defterdar: bir hafta ileri: /dd demo raid ; kapatmak için: /dd demo"))
end

-- bir sonraki raid: butun demo kayitlari bir hafta eskir, verilen puanlar gecerli olur
local function nextDemoRaid()
  if not demo then return end
  local week = 7 * 86400
  for _, e in ipairs(demo.records) do
    e.t, e.u = e.t - week, e.u - week
    if e.s and e.k ~= "LP" then e.s = e.s:gsub("@(%d+)", function(t) return "@" .. (t - week) end) end
  end
  if refresh then refresh() end
  demoDrops()
  print(T("Defterdar: demo, yeni raid. Verdiğin puanlar artık roll'lara eklenir"))
end

-- ---------- Minimap butonu (surukleyerek yeri degisir) ----------
local function buildMinimapButton()
  mini = CreateFrame("Button", "DefterdarMinimapButton", Minimap)
  mini:SetSize(31, 31)
  mini:SetFrameStrata("MEDIUM")
  mini:SetFrameLevel(8)
  local icon = mini:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\AddOns\\Defterdar\\icon")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 6, -5)
  icon:SetTexCoord(0, 1, 0, 1)
  local ring = mini:CreateTexture(nil, "OVERLAY")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT")

  local function place()
    local angle = math.rad(DefterdarAyar.aci)
    local radius = Minimap:GetWidth() / 2 + 8
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
  end
  local function drag()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local x, y = GetCursorPosition()
    DefterdarAyar.aci = math.deg(math.atan2(y / scale - my, x / scale - mx))
    place()
  end

  mini:RegisterForDrag("LeftButton")
  mini:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", drag) end)
  mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  local function tip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Defterdar")
    GameTooltip:AddLine(T("Tıkla: aç / kapat"), 1, 1, 1)
    GameTooltip:AddLine(T("Sağ tık: kayıt aç / kapat"), 1, 1, 1)
    GameTooltip:AddLine(recordState(), 1, 1, 1)
    GameTooltip:Show()
  end
  mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mini:SetScript("OnClick", function(self, mouse)
    if mouse == "RightButton" then
      toggleRecording()
      tip(self)
    else
      toggleWindow()
    end
  end)
  mini:SetScript("OnEnter", tip)
  mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
  place()
  mini:SetShown(DefterdarAyar.minimap)
end

C_Timer.NewTicker(0.2, tickRoll)

-- ---------- Raide girince sor ----------
do
local frame

gate.key = function() return (raidName() or "-") .. "|" .. nightOf(GetServerTime()) end

-- true acik, false kapali, nil cevap bekleniyor, "out" raid disinda
gate.state = function()
  if demo then return true end
  if not DefterdarAyar.raidSor then return not DefterdarKarakter.kapali end
  if not (IsInRaid() and select(2, IsInInstance()) == "raid") then return testMode or "out" end
  local answer = DefterdarKarakter.raid
  if answer and answer.key == gate.key() then return answer.on end
end

-- cevap yalnizca sorulan raidin bekleyenlerini kapsar
local function flush(keep)
  local held, count = gate.held, 0
  gate.held = {}
  for _, one in ipairs(held) do
    if keep and one.key == gate.key() then
      one.save()
      count = count + 1
    end
  end
  return count
end

gate.set = function(on)
  DefterdarKarakter.raid = { key = gate.key(), on = on }
  local count = flush(on)
  gate.check()
  print("Defterdar: loot " .. recordState())
  if on and count > 0 then print(string.format(T("Defterdar: bekleyen %d item kaydedildi"), count)) end
end

local function build()
  local f = popup(UIParent, "DefterdarRaidAsk", 400, 160, "Loot kaydı")
  f.what = label(f, "GameFontHighlight", "")
  f.what:SetPoint("TOP", 0, -46)
  f.note = label(f, "GameFontNormalSmall", "")
  f.note:SetPoint("TOP", 0, -74)
  button(f, "Evet", 110, 80, -118, function() gate.set(true) end)
  button(f, "Hayır", 110, 210, -118, function() gate.set(false) end)
  f.onClose = function()
    print(T("Defterdar: kayıt KAPALI. Açmak için minimap butonuna sağ tıkla, item düşünce yeniden sorulur"))
  end
  frame = f
end

gate.check = function()
  if recordButton then recordButton:SetText(recordState()) end
  local state = gate.state()
  if state ~= nil then
    if frame then frame:Hide() end
    if state ~= "out" then flush(state) end   -- olup disari cikinca bekleyenler durur
    return
  end
  if not frame then build() end
  frame.what:SetText(string.format(T("Kayıt kapalı. %s kaydedilsin mi?"), raidName() or "-"))
  frame.note:SetText(#gate.held > 0 and "|cffffaa33" .. string.format(T("%d item cevabını bekliyor"), #gate.held) .. "|r"
    or RENK.hexSoluk .. T("Cevabın bu raid gecesi için geçerli.") .. "|r")
  frame:Show()
end

-- tema ya da dil degisince pencere yeniden kurulur
gate.rebuild = function()
  if frame then frame:Hide() end
  if gate.mats then gate.mats:Hide() end
  frame, gate.mats = nil, nil
  if gate.state() == nil then gate.check() end
end
end

-- ---------- Eski ortak defter (1.7.4 oncesi) ----------
-- Onceden butun karakterler ayni defteri kullanirdi. O veri DefterdarKayitlar ve digerlerinde
-- oldugu gibi durur, hic degistirilmez ; istenen karaktere kopyalanir
local askTransfer

do
local frame
local tries = 0

local function copy(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = copy(v) end
  return out
end

local function transfer()
  local redraw = refresh
  refresh = nil   -- her kayitta degil, sonda bir kez cizilir
  for _, e in ipairs(DefterdarKayitlar or {}) do merge(copy(e)) end
  refresh = redraw
  for name in pairs(DefterdarLiderler or {}) do
    if shortName(name) ~= me() then LIDERLER[shortName(name)] = true end
  end
  for key, text in pairs(DefterdarYoksay or {}) do DefterdarKarakter.yoksay[key] = text end
  for id, name in pairs(DefterdarAyar.havuz or {}) do DefterdarKarakter.havuz[id] = name end
  DefterdarKarakter.sr = DefterdarKarakter.sr or copy(DefterdarSR)
  DefterdarAyar.sahibi = me()
  if refresh then refresh() end
  sync()
end

local function build()
  local f = popup(UIParent, "DefterdarTransfer", 440, 190, "Defteri aktar")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f.what = label(f, "GameFontHighlight", "")
  f.what:SetPoint("TOP", 0, -48)
  f.note = label(f, "GameFontNormalSmall", "", RENK.soluk)
  f.note:SetPoint("TOP", 0, -76)
  f.note:SetWidth(400)
  button(f, "Evet", 110, 100, -148, function()
    f:Hide()
    DefterdarKarakter.soruldu = true
    transfer()
    print(string.format(T("Defterdar: defter %s karakterine aktarıldı"), me()))
  end)
  button(f, "Hayır", 110, 230, -148, function()
    f:Hide()
    DefterdarKarakter.soruldu = true
    print(T("Defterdar: bu karakter boş defterle başladı. Sonradan aktarmak için: /dd aktar"))
  end)
  frame = f
end

-- login: giriste kendiliginden ; baska karaktere aktarildiysa yeniden sorulmaz
askTransfer = function(login)
  if demo then return end
  local count, leaders = 0, 0
  for _, e in ipairs(DefterdarKayitlar or {}) do
    if e.d == 0 and e.k ~= "LP" then count = count + 1 end
  end
  for _ in pairs(DefterdarLiderler or {}) do leaders = leaders + 1 end
  local owner = DefterdarAyar.sahibi
  if login and (DefterdarKarakter.soruldu or owner) then return end
  if #(DefterdarKayitlar or {}) + leaders == 0 then
    if not login then print(T("Defterdar: aktarılacak eski defter yok")) end
    return
  end
  if login then
    -- alt karakterde yanlislikla Evet denmesin: pencere yalnizca Officer ve ustunde kendiliginden acilir
    if IsInGuild() and GetNumGuildMembers() == 0 and tries < 12 then
      tries = tries + 1
      C_Timer.After(5, function() askTransfer(true) end)
      return
    end
    if blocked(me()) then
      print(T("Defterdar: bu karakterin defteri ayrı ve boş. Eski defteri buraya almak için: /dd aktar"))
      return
    end
  end
  if not frame then build() end
  frame.what:SetText(string.format(T("Eski ortak defter: %d kayıt, %d raid lideri"), count, leaders))
  frame.note:SetText(string.format(T("Artık her karakterin defteri ayrı. Eski defter %s karakterine aktarılsın mı? Yalnızca raide girdiğin karakterde Evet de."), me())
    .. (owner and "\n|cffff5555" .. string.format(T("Daha önce %s karakterine aktarıldı."), owner) .. "|r" or ""))
  frame:Show()
end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, ...)
  -- demoda yalnizca oyuncunun kendi /roll'u dinlenir ; gercek raid baslarsa demo kapanir
  if demo and event ~= "CHAT_MSG_ADDON" then
    if IsInRaid() then stopDemo() elseif event ~= "CHAT_MSG_SYSTEM" then return end
  end
  if event == "ADDON_LOADED" then
    if ... ~= "Defterdar" then return end
    DefterdarAyar = DefterdarAyar or {}
    -- defter karaktere ozel ; ayarlar (dil, tema, minimap...) butun karakterlerde ortak
    DefterdarKarakter = DefterdarKarakter or {}
    for _, key in ipairs({ "kayitlar", "liderler", "yoksay", "havuz" }) do
      DefterdarKarakter[key] = DefterdarKarakter[key] or {}
    end
    for key, value in pairs({ minimap = true, aci = 200, tooltip = true, adet = 10, sor = true, duyur = false, sure = 15, tema = "klasik", raidSor = true }) do
      if DefterdarAyar[key] == nil then DefterdarAyar[key] = value end
    end
    RENK = TEMALAR[DefterdarAyar.tema] or TEMALAR.klasik
    DefterdarAyar.deci = DefterdarAyar.deci or {}   -- elle secilen enchanter'lar
    DefterdarAyar.son = DefterdarAyar.son or {}   -- officer -> son yanit zamani
    buildMinimapButton()
    if DefterdarKarakter.kapali and not DefterdarAyar.raidSor then print(T("Defterdar: loot kaydı KAPALI, açmak için /defterdar")) end
    LIDERLER = {}
    for name in pairs(DefterdarKarakter.liderler) do LIDERLER[shortName(name)] = true end
    DefterdarKarakter.liderler = LIDERLER
    C_Timer.After(4, function() askTransfer(true) end)
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    if TooltipDataProcessor then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onTooltip)
    end
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    f:RegisterEvent("CHAT_MSG_LOOT")
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:RegisterEvent("CHAT_MSG_RAID_WARNING")
    f:RegisterEvent("LOOT_READY")
    f:RegisterEvent("CHAT_MSG_SYSTEM")
    f:RegisterEvent("START_LOOT_ROLL")
    if IsInGuild() then C_GuildInfo.GuildRoster() end
    C_Timer.After(10, sync)
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    C_Timer.After(3, function()
      gate.scan()
      gate.check()
    end)   -- raid adi hemen hazir olmayabilir
  elseif event == "GROUP_ROSTER_UPDATE" then
    -- instance icinde raide cevrilen grup ; X ile kapatilan pencere her grup degisiminde geri gelmesin
    if gate.inRaid ~= IsInRaid() then
      gate.inRaid = IsInRaid()
      gate.check()
    end
  elseif event == "CHAT_MSG_LOOT" then
    local msg, _, _, _, player = ...
    onLoot(msg, player)
  elseif event == "CHAT_MSG_SYSTEM" then
    onRoll((...))
  elseif event == "LOOT_READY" then
    onLootWindow()
  elseif event == "CHAT_MSG_RAID_WARNING" then
    onAnnounce((...))
  elseif event == "START_LOOT_ROLL" then
    onAnnounce(GetLootRollItemLink and GetLootRollItemLink((...)))
  else
    local prefix, msg, channel, sender = ...
    if prefix == PREFIX then onSync(msg, channel, sender) end
  end
end)

SLASH_DEFTERDAR1 = "/defterdar"
SLASH_DEFTERDAR2 = "/dd"
SlashCmdList.DEFTERDAR = function(q)
  q = strtrim(q)
  if q:lower() == "sync" then sync() return end
  if q:lower() == "sr" then openSR() return end
  if q:lower() == "aktar" then askTransfer() return end
  if q:lower() == "enchanter" then
    gate.scan()
    local names = {}
    for _, name in pairs(gate.enchanters or {}) do names[#names + 1] = name end
    table.sort(names)
    print(string.format(T("Defterdar: guild'de %d enchanter: %s"), #names, #names > 0 and table.concat(names, ", ") or "-"))
    return
  end
  if q:lower() == "party" then openKura() return end
  if q:lower() == "loot" then
    dismissed = false
    if roll then roll.hidden = nil end
    drawDrops()
    drawRolls()
    if #drops == 0 then print(T("Defterdar: bekleyen item yok")) end
    return
  end
  if q:lower() == "demo" then toggleDemo() return end
  if q:lower() == "demo raid" then nextDemoRaid() return end
  if q:lower() == "test" then
    testMode = not testMode
    print(T(testMode and "Defterdar: TEST AÇIK - yeşil ve üstü her loot kaydedilir" or "Defterdar: test kapalı"))
    return
  end
  local cmd, name = q:match("^lider%s*(%S*)%s*(.-)$")
  if cmd then
    if cmd == "ekle" and name ~= "" then
      local problem = addLeader(name)
      if problem then print("Defterdar: " .. problem) end
    end
    if cmd == "sil" then LIDERLER[shortName(name)] = nil end
    local names = {}
    for k in pairs(LIDERLER) do names[#names + 1] = k end
    print(T("Defterdar liderleri: ") .. table.concat(names, ", "))
    return
  end
  toggleWindow()
end
