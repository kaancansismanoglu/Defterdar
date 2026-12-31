# Defterdar

![Defterdar](media/banner.png)

**World of Warcraft: Forever için raid loot geçmişi.** Kim hangi itemi ne zaman, hangi raidde ve hangi raid lideriyle aldı.

*Defterdar*, Osmanlı'da hazineden ve hesap defterlerinden sorumlu görevliydi. Bu da guild'inizin loot defterini tutuyor.

[English README](README.md)

## Nasıl çalışır

1. **Reserve listesini aktarın.** Raidden önce softres.it export'unu yapıştırın.
2. **Roll açın.** Loot düşünce raid lideri tek tıkla SR, MS ya da OS roll'unu açar ve geçerli roll'ları sıralı görür.
3. **Deftere yazılır.** Item, alan kişi, tarih, raid ve raid lideriyle kaydedilir ve eklediğiniz officer'larla paylaşılır.

![Raid item geçmişi](media/screenshots/1-raid-history.png)

## Özellikler

- **Otomatik kayıt:** Raide girince Defterdar kaydedilsin mi diye sorar. Evet derseniz epic ve üstü loot chatten kaydedilir. Reserve edilenler ve kendi listenizdeki item'ler her kalitede kaydedilir. Kayıt kapatılabilir, istenmeyen itemler yoksayılabilir.
- **SR, MS ve OS:** Her kaydın bir türü vardır. Raid lideri roll'u Defterdar'dan açarsa SR ve MS kendiliğinden yazılır, diğer durumlarda küçük bir pencere sorar.
- **Soft reserve:** Düşen itemi kimlerin reserve ettiği ve daha önce kimin aldığı görünür. Butonla ya da otomatik duyurulabilir.
- **Roll:** Geri sayım (varsayılan 15 saniye), SR'da yalnızca reserve edenler, geç ve geçersiz roll'lar sayılmaz, eşitlikte tekrar roll, ilk üç raid sohbetine yazılır. Aynı itemden birden fazla düşerse her biri ayrı roll'lanır.
- **DE:** Kimsenin istemediği item'in materyalleri için roll açın, raiddeki enchanter'ı listeden seçin, iki tarafa da özel mesaj gitsin. Bu item'ler kaydedilmez.
- **Master Loot:** Item, roll listesinden onaylanarak verilir.
- **SR kaybedenler ve loot puanı:** Reserve ettiği iteme roll atıp kaybedenler listelenir, officer tek tıkla +5 verir. Puan sonraki raidden itibaren SR roll'una eklenir, birikir ve SR item'i kazanınca sıfırlanır.
- **Officer senkronu:** Eklenen, düzeltilen ve silinen kayıtlar seçtiğiniz officer'larla paylaşılır.
- **Arama ve geçmiş:** Arama, raid ve tarih filtresi, oyuncu ve raid özeti, item tooltip'inde daha önce alanlar.
- **Parti Davet:** Kura sitesinden aldığınız listeyi yapıştırın, kimin online olduğunu görün, oyuncuları tek tek davet edin ya da fısıldayın. Tıklamadan hiçbir şey gönderilmez.
- **Demo modu:** Loot, roll, SR kaybedenler ve loot puanını uydurma bir raidde tek başınıza deneyin. Hiçbir şey kaydedilmez ve gönderilmez.
- **Excel ve Google Sheets çıktısı**, yedek alma ve geri yükleme.
- **Türkçe ve İngilizce**, Klasik ve Modern tema.

| Roll ve duyurular | SR kaybedenler |
|---|---|
| ![Roll](media/screenshots/2-rolls.png) | ![SR kaybedenler](media/screenshots/3-sr-losses.png) |
| **Loot puanı ve raid özeti** | **Oyuncu özeti ve tooltip** |
| ![Loot puanı](media/screenshots/4-loot-points.png) | ![Oyuncu özeti](media/screenshots/5-player-and-tooltip.png) |

*Görseller, addon'un kendi arayüz kodundan uydurma oyuncularla çizilmiş önizlemelerdir. Yazı tipi oyunda biraz farklı görünür.*

## Komutlar

| Komut | Ne yapar |
|---|---|
| `/defterdar` ya da `/dd` | Pencereyi açar ya da kapatır, minimap butonuyla aynı |
| `/defterdar sr` | Soft reserve aktarma penceresini açar |
| `/defterdar party` | Parti Davet penceresini açar |
| `/defterdar loot` | Gizlenen loot ve roll ekranını geri açar |
| `/defterdar sync` | Hemen senkronlar |
| `/defterdar lider` | Ekli officer'ları listeler |
| `/defterdar lider ekle Ad` | Officer ekler |
| `/defterdar lider sil Ad` | Officer'ı çıkarır |
| `/defterdar enchanter` | Guild'deki enchanter'ları listeler |
| `/defterdar aktar` | 1.7.4 öncesindeki ortak defteri bu karaktere aktarır |
| `/defterdar demo` | Demo modu: her şeyi tek başına denemek için uydurma raid. Hiçbir şey kaydedilmez ve gönderilmez |
| `/defterdar demo raid` | Demoda bir hafta sonraki raide geçer |
| `/defterdar test` | Test modu: reload'a kadar her yerde yeşil ve üstü loot'u kaydeder |

## Kurulum

CurseForge'dan kurun ya da `Defterdar` klasörünü `World of Warcraft/_forever_/Interface/AddOns/` içine koyup oyunu yeniden başlatın.

## Senkron ve gizlilik

- İki officer birbirini eklemeli, aynı guild'de ve aynı anda çevrimiçi olmalıdır.
- Yalnızca adı `Officer` olan guild rütbesi ve üstü senkron yapabilir.
- Kayıtlar yalnızca listenizdeki officer'lara addon fısıltısıyla gider. Son 30 günün değişiklikleri gönderilir.
- Her karakterin defteri ayrıdır. Dil, tema gibi ayarlar ortaktır.
- Her şey kendi bilgisayarınızdaki SavedVariables dosyasında durur. Addon'un içinde oyuncu verisi yoktur.
- Kayıtları alan herkeste bir kopya kalır. Roll duyuruları, loot puanlarıyla birlikte raid sohbetinde herkese görünür.

## Guild'inize göre ayarlayın

Bu değerler `Defterdar/Defterdar.lua` dosyasının başındadır. Senkron yapan herkeste aynı olmalıdır.

| Değer | Anlamı |
|---|---|
| `PUAN` | Kaybedilen SR roll'u başına puan, 0 kapatır |
| `OFFICER` | Senkron yapabilen en düşük guild rütbesi |
| `RAIDLER` | Raid filtresindeki raidler |
| `MIN_KALITE` | Kaydedilecek en düşük item kalitesi (4 = epic) |

## İletişim

Hata bulduysanız ya da öneriniz varsa [GitHub](https://github.com/kaancansismanoglu/Defterdar/issues) üzerinden bildirin ya da Discord'dan ulaşın: **kaenns**

## Lisans

MIT, bkz. [LICENSE](LICENSE).

Defterdar bağımsız, hayran yapımı bir addon'dur. Blizzard Entertainment, Gargul ve softres.it ile bağlantısı yoktur, onlar tarafından onaylanmamıştır. Gargul kodu içermez.
