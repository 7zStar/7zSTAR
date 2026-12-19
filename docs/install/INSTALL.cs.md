<!-- synced-with: docs/INSTALL.md @ b009d2c -->
# Instalace 7zSTAR

[English](../INSTALL.md) · [繁體中文](INSTALL.zh-Hant.md) · [简体中文](INSTALL.zh-Hans.md) · [Deutsch](INSTALL.de.md) · [Français](INSTALL.fr.md) · [Español](INSTALL.es.md) · [Português (Brasil)](INSTALL.pt-BR.md) · [日本語](INSTALL.ja.md) · [Tiếng Việt](INSTALL.vi.md) · [Русский](INSTALL.ru.md) · [한국어](INSTALL.ko.md) · [Italiano](INSTALL.it.md) · [Polski](INSTALL.pl.md) · [Türkçe](INSTALL.tr.md) · [Nederlands](INSTALL.nl.md) · [Українська](INSTALL.uk.md) · [Bahasa Indonesia](INSTALL.id.md) · [ไทย](INSTALL.th.md) · **Čeština** · [Magyar](INSTALL.hu.md) · [Română](INSTALL.ro.md) · [Svenska](INSTALL.sv.md) · [Ελληνικά](INSTALL.el.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [فارسی](INSTALL.fa.md) · [עברית](INSTALL.he.md) · [Esperanto](INSTALL.eo.md)

*Pokud se obsah liší od anglické verze, platí anglická verze.*

Podrobnosti ke stručnému návodu v souboru [README](../readme/README.cs.md): systémové požadavky, varování SmartScreen, Inteligentní řízení aplikací a ověření staženého souboru, tři balíčky, kontextová nabídka Windows 11, přidružení souborů a odinstalace.

## Systémové požadavky

**Windows 7 nebo Windows Server 2008 R2, x64 nebo x86. Na arm64 Windows 10.**
Nic dalšího není potřeba: běhová knihovna jazyka C je připojena staticky (`-MT`), takže binární soubory importují jen vlastní knihovny DLL systému Windows – žádný redistribuovatelný balíček ani .NET.

Tato spodní hranice je *odvozena* z toho, co balíčky vyžadují, a byla otestována na Windows 7 SP1 s nainstalovanými pozdějšími aktualizacemi (mimo jiné s PowerShellem 5.1), na Windows 10 22H2 a Windows 11, vše 64bitové. Na Windows 7 a 10 test zahrnoval instalaci a odinstalaci x64 `.msi` pro všechny uživatele i pro jednoho uživatele, instalační průvodce, x64 `.zip`, všechny přidané kodeky a formáty tar na jeden krok, kontextovou nabídku, přidružení souborů a soubor nápovědy a také x86 `.msi` a `.zip` spuštěné na 64bitovém Windows. Nic jiného ve Windows testováno nebylo: ani Windows 8 a 8.1, ani Windows Server, 32bitové Windows, hardware s arm64 nebo Windows 7 bez uvedených aktualizací. Tato hranice je také vyšší než u původního 7-Zip, jehož binární soubory se stále načtou ve Windows XP. Za tím stojí tři věci a ta druhá je ta, kterou žádné nastavení sestavení nezvrátí:

- `.msi` deklaruje `InstallerVersion="500"` a Instalační služba systému Windows 5.0 byla dodávána „with Windows Server 2008 R2 and later and Windows 7 and later“ ([Microsoft][msi-versions]). Přenosný `.zip` instalační službou systému Windows neprochází, ale viz následující dva body.
- **zstd a fast-lzma2 používají synchronizaci, která existuje až od Windows Vista.** Obě si ve vlastních hlavičkových souborech vynucují `_WIN32_WINNT 0x0600` a přímo volají `InitializeConditionVariable` / `SleepConditionVariableCS`, takže `7z.dll` a `7za.exe` – dva binární soubory s přeloženými kodeky – importují čtyři funkce, které Windows XP a Server 2003 nemají. `7z.dll` z původního 7-Zip žádnou z nich neimportuje.
- Sada nástrojů: soubory se sestavují ve Visual Studiu 2022, jehož seznam podporovaných cílů začíná Windows 7 a novějšími – u Windows Vista a Server 2008 je uvedeno „No“ ([Microsoft][vs-targeting]). Verze propojeného subsystému je 6.0 na x64 a x86 a 6.2 na arm64 a Windows na arm64 začíná Windows 10 tak jako tak.

Windows Vista a Server 2008 leží mezi tím: binární soubory by se načetly, ale sada nástrojů je nepodporuje, instalační program tam nepoběží a 7zSTAR na nich není testován.

**Linux je podporován pouze jako sestavení pro příkazový řádek; macOS podporován není.**
Fork sestavuje nativní `7zz` (konzolový program `Alone2`) pomocí gcc a vlastního makefilu, který zahrnuje ty původní a žádný z nich neupravuje:
`cd CPP/7zip/Bundles/Alone2 && make -j"$(nproc)" -f makefile.7zstar.gcc`.
Bylo sestaveno a testováno jen na Ubuntu 24.04 s gcc 13.3 (x86-64): sestavení je s příznaky původního projektu bez varování, smoke test o 77 kontrolách projde a 25 interoperabilitních vektorů vytvořených ve Windows a 37 vytvořených v Linuxu dává stejné výsledky jako ve Windows. Dva soubory vlastněné forkem, kterých se port dotkl, se ve Windows nadále sestaví beze změny (čisté sestavení x64, smoke testy i zpětné čtení interoperability vše projdou). Grafické rozhraní není. Ostatní linuxové cíle původního projektu (`7za`, `7zr`, `7z.so`) podporovány nejsou: v jejich seznamech objektů pro gcc chybí to, co změny forku v obslužných modulech původního projektu potřebují, takže se očekává, že se nepodaří slinkovat. Jiné architektury, distribuce a překladače ověřeny nebyly a macOS nebyl nikdy sestaven, takže nelze uvést žádné `MACOSX_DEPLOYMENT_TARGET`. Postup sestavení, testy a známá omezení jsou v `build/linux/README.md`; interoperabilita s nástroji pro Linux je v `test/interop/REPORT.md`.

[msi-versions]: https://learn.microsoft.com/en-us/windows/win32/msi/released-versions-of-windows-installer
[vs-targeting]: https://learn.microsoft.com/en-us/visualstudio/releases/2022/compatibility

## Nepodepsané balíčky, SmartScreen a Inteligentní řízení aplikací

**Instalační balíčky a programy ve vydání 7zSTAR nejsou podepsány kódem od certifikační autority** a tento projekt nevlastní žádný certifikát pro podepisování kódu. Windows proto nedokáže poznat, kdo soubor vydal, a když poprvé spustíte `.msi` nebo program z `.zip`, může je Filtr SmartScreen v programu Microsoft Defender zastavit varováním. Vývojářská dokumentace Microsoftu uvádí „No signature“ jako jeden z případů, kdy se zobrazí varování s názvem „Systém Windows ochránil váš počítač“, kde musí uživatel před spuštěním aplikace zvolit „Přesto spustit“ ([Microsoft][smartscreen-rep]). Podnikové zásady mohou tuto možnost úplně odebrat; na takovém počítači se obraťte na toho, kdo ho spravuje.

Malý balíček, který umísťuje 7zSTAR na první úroveň kontextové nabídky Windows 11 (uvnitř `.msi` pro všechny uživatele), také není podepsán a instalační program do vašeho počítače nepřidává žádný certifikát; co dělá a jak ho odmítnout, viz [kontextová nabídka Windows 11](#kontextová-nabídka-windows-11).

Varování není důkazem, že je soubor špatný, a jeho absence by nebyla důkazem, že je soubor dobrý. Co si můžete ověřit sami, je to, že vaše kopie je přesně ta, která je zveřejněna na stránce vydání. Každé vydání obsahuje soubor `SHA256SUMS`: jeden řádek na balíček, hash SHA-256 následovaný názvem souboru.

1. Stáhněte balíček a `SHA256SUMS` ze stejné stránky vydání do stejné složky.
2. V této složce otevřete PowerShell a porovnejte. Název nahraďte souborem, který jste stáhli:

   ```powershell
   $name = '7zSTAR-26.06.1-x64.msi'
   $expected = ((Get-Content .\SHA256SUMS | Where-Object { $_ -match ([regex]::Escape($name) + '$') }) -split '\s+')[0]
   $actual   = (Get-FileHash -Algorithm SHA256 -LiteralPath $name).Hash
   $actual -eq $expected
   ```

   `True` znamená, že hashe jsou shodné. Chcete-li je porovnat sami, spusťte `Get-FileHash -Algorithm SHA256 .\7zSTAR-26.06.1-x64.msi` a najděte stejný název souboru v `SHA256SUMS`; porovnání nerozlišuje velká a malá písmena.
3. Pokud dostanete `False` nebo název souboru v `SHA256SUMS` není, soubor nespouštějte: smažte ho a stáhněte znovu. Pokud stále nesouhlasí, nahlaste to prosím způsobem popsaným v [SECURITY.md](../../SECURITY.md).

`SHA256SUMS` pokrývá jen soubory nahrané k danému vydání. Sestavení stejného tagu vlastními silami dá jiné hashe (balíčky si zaznamenávají, kdy byly sestaveny) a zdrojový kód se zveřejňuje s každým vydáním, pokud byste raději sestavili program sami: viz [build/README.md](../../build/README.md).

Jakmile hashe sedí a jste spokojeni s tím, odkud soubor pochází:

- **`.msi`** – spusťte ho jako obvykle. Pokud ho SmartScreen zastaví, zvolte možnost spustit ho přesto („Přesto spustit“ v českém Windows). Okno s varováním možná bude nutné nejprve rozbalit: na testovaném počítači s Windows 10 nabízelo jen tlačítko pro nespuštění souboru, dokud se neklikl odkaz „Další informace“ pod jeho zprávou. `.msi` pro všechny uživatele pak vyžádá schválení správcem jako každý jiný instalační program.
- **`.zip`** – rozbalte ho a spusťte `7zFM.exe` nebo `7z.exe` ze složky. Programy uvnitř jsou také nepodepsané, takže Windows může při prvním spuštění každého z nich zobrazit stejné varování.

SmartScreen varuje podle toho, jak dobře je soubor znám, nejen podle podpisů; soubor, který si stáhlo málo lidí, ho může vyvolat, i když je podepsaný. Nic z toho na tom nic nemění a žádný z výše uvedených kroků SmartScreen nevypíná.

### Inteligentní řízení aplikací ve Windows 11

Na některých počítačích s Windows 11 je zapnutá přísnější ochrana zvaná **Inteligentní řízení aplikací**. Když je zapnutá, Windows blokuje nepodepsané soubory, pokud za ně neručí cloudová služba Microsoftu, a nové vydání takový záznam obvykle nemá ([Microsoft][sac-faq], [Microsoft][smartscreen-rep]). Na rozdíl od varování SmartScreen nemá tato blokace možnost soubor přesto spustit a FAQ Microsoftu uvádí, že neexistuje způsob, jak Inteligentní řízení aplikací pro jednotlivou aplikaci obejít.

Co se stalo, když byl 7zSTAR 26.05.1 vyzkoušen na Windows 11 Pro 25H2 (build 26200.8037) se zapnutým Inteligentním řízením aplikací:

- **Instalační balíčky `.msi` byly zablokovány**, ten pro všechny uživatele i ten pro jednoho uživatele. Instalační služba systému Windows zobrazila své hlášení 1625, které v českém Windows zní „Tato instalace je zakázána zásadami nastavenými správcem systému.“ Některé jazyky zobrazení nemají překlad tohoto hlášení a Windows je pak zobrazí v jazyce, ve kterém byl nainstalován. Oznámení Zabezpečení Windows uvedlo, že Inteligentní řízení aplikací soubor zablokovalo, protože Windows nemohl zjistit, kdo ho vydal, a není to aplikace, kterou Windows zná. Nebyla žádná možnost pokračovat a `msiexec /i ... /qn` vrátil chybu 1625.
- **Program z `.zip` fungoval.** `7zFM.exe` rozbalený z přenosného `.zip` se ve stejném testu spustil normálně. Zda Windows nepodepsanému programu dovolí běžet, je jeho vlastní posouzení daného souboru, takže na vašem počítači to může být jinak.
- Krátce po zapnutí Inteligentního řízení aplikací se `.msi` několik minut instalovalo, než se začalo blokovat. Příčina nebyla nalezena, takže úspěch hned po zapnutí neznamená, že je instalační program povolen.

Takže na počítači, kde je Inteligentní řízení aplikací zapnuté, **instalační balíčky nelze nainstalovat** a kontrola `SHA256SUMS` na tom nic nemění. Změní to vypnutí v části Zabezpečení Windows > Řízení aplikací a prohlížečů > Nastavení Inteligentního řízení aplikací. V testu volba vypnutí zabrala okamžitě bez restartu a instalační balíčky se pak nainstalovaly. Je to nastavení pro celý počítač a nic zde po vás nechce, abyste ho změnili: je to vaše rozhodnutí, nebo rozhodnutí vašeho správce na spravovaném počítači.

Dobré je také nejprve vědět, zda lze funkci znovu zapnout. FAQ Microsoftu uvádí, že nedávné aktualizace Windows umožňují Inteligentní řízení aplikací znovu zapnout bez čisté instalace Windows, takže ve verzi bez nich může být vypnutí trvalé. Na zde testovaném sestavení byla možnost zapnout ho po vypnutí stále nabízena; to je výsledek testu, ne příslib pro vaši verzi.

[smartscreen-rep]: https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation
[sac-faq]: https://support.microsoft.com/en-us/windows/smart-app-control-frequently-asked-questions-285ea03d-fa88-4d56-882e-6698afdb7003

## Instalace

Tři balíčky, všechny sestavené skriptem `installer\Build-Package.ps1` (balíček pro jednoho uživatele s `-PerUser`):

| | `.msi` | `-user.msi` | `.zip` |
|---|---|---|---|
| Instaluje pro | všechny účty | instalující účet | - |
| Kontextová nabídka Průzkumníka souborů | ano | ano, jen klasická nabídka ([níže](#balíček-pro-jednoho-uživatele)) | ne |
| Nabídka Start (položka) | ano | ano | ne |
| Vyžaduje správce | ano | ne | ne |
| Odebrání | *Nainstalované aplikace* v Nastavení | *Nainstalované aplikace* v Nastavení | smazat složku |

*Nainstalované aplikace* je název ve Windows 11. Windows 10 nazývá stejnou stránku *Aplikace a funkce* a ve Windows 7 je to *Programy a funkce* v části Ovládací panely.

Použijte balíčky, které odpovídají samotnému Windows: x86 na 32bitovém Windows, x64 na 64bitovém Windows, arm64 na Windows na zařízeních Arm (balíčky arm64 jsou sestaveny, ale nikdy nebyly spuštěny). Rozšíření shellu x86 je 32bitové a 64bitový Průzkumník souborů ho načíst nemůže, takže na 64bitovém Windows nemá x86 `-user.msi` kontextovou nabídku vůbec a x86 `.msi` ji má jen ve Windows 11 a jen pro účty, které zaregistrovaly jeho balíček pro Windows 11 (ten, který instaloval, nebo ten, který spustil `-Register`, viz níže).

MSI se instaluje do `Program Files\7zSTAR` – vždy: na rozdíl od balíčku pro jednoho uživatele nenabízí volbu složky a ignoruje `INSTALLFOLDER` na příkazovém řádku, protože tato složka obsahuje skript, který instalační program spouští jako SYSTEM, a knihovnu DLL, kterou načítá Průzkumník souborů každého uživatele, a složka vytvořená jinde (například pod `C:\`) je zapisovatelná pro každého uživatele. Registruje vlastní CLSID rozšíření shellu a vlastní registrový hive `Software\7zSTAR` a každý klíč kontextové nabídky pojmenovává `7zSTAR`, takže se s oficiálním 7-Zip nekříží ani ho neodebírá. Viz [installer/GUIDS.md](../../installer/GUIDS.md).

Spouští běžného instalačního průvodce (welcome, licence, setup type, optional feature tree, finish – tedy uvítání, licence, typ instalace, strom volitelných funkcí, dokončení) a tichá instalace stále funguje beze změny (`msiexec /i 7zSTAR-<version>-<arch>.msi /qn`), protože msiexec v tichém režimu celou posloupnost uživatelského rozhraní přeskočí. Průvodce je jen v angličtině, i na Windows nastaveném na jiný jazyk (viděno na tradičním čínském Windows 10; `.msi` je sestaveno bez dalšího jazyka) a na jeho poslední stránce je ve výchozím stavu zaškrtnuto *Launch 7zSTAR File Manager*.

### Upgrade z 7-ZSTar 26.05.1

Do verze 26.05.1 včetně se 7zSTAR jmenoval 7-ZSTar. Nainstalujte 26.06.1 přes starou verzi balíčkem stejného druhu – `.msi` přes `.msi`, `-user.msi` přes `-user.msi` – a ta se nahradí; odinstalovávat ji předem nemusíte. Program se přesune do `Program Files\7zSTAR` (u balíčku pro jednoho uživatele do `%LOCALAPPDATA%\Programs\7zSTAR`) a podle toho se přejmenují i jeho klíče v registru, ProgID typů souborů a balíček pro Windows 11:

- **Nastavení** – rozvržení správce souborů, výchozí volby komprese a rozbalování, možnosti kontextové nabídky – se zkopíruje z `HKCU\Software\7-ZSTar` do `HKCU\Software\7zSTAR`, když daný účet 7zSTAR použije poprvé. Starý klíč zůstane na místě.
- **Přidružení souborů je potřeba nastavit znovu.** Instalační program odebere staré ProgID `7-ZSTar.<ext>` instalujícího účtu, které ukazují na odstraněný program, a `.msi` pro všechny uživatele odebere i ProgID nastavené pro všechny uživatele; přiřaďte formáty znovu podle popisu [níže](#přidružení-souborů-a-co-s-nimi-dělá-odinstalace). Ostatním účtům zůstanou staré položky, dokud neudělají totéž.
- Přenosný `.zip` se rozbalí do nové složky; starou smažte sami.

### Kontextová nabídka Windows 11

Ve Windows 11 je položka v nabídce první úrovně, ne ukrytá pod *Zobrazit další možnosti*, kde oficiální 7-Zip a WinRAR stále sedí. Windows 11 uvádí rozšíření shellu v nabídce první úrovně jen tehdy, když přichází s identitou balíčku, proto MSI vedle programu dodává malý balíček MSIX pouze s identitou a při instalaci ho registruje. Klasická registrace je zachována také. Právě ta zajišťuje položku v kontextové nabídce ve Windows 10 a Windows 7, jejichž nabídka má jedinou úroveň bez *Zobrazit další možnosti*, a právě ta zachovává funkčnost pro každého, kdo obnovil starou kontextovou nabídku.

Tento balíček je **nepodepsaný** a instalační program do vašeho počítače nepřidává žádný certifikát. Windows přijme nepodepsaný balíček tohoto druhu jen od správce, takže zvýšená část instalačního programu balíček umístí do počítače a instalační program ho pak zaregistruje pro účet, který instaluje. Odstraní také certifikát podepsaný sám sebou, který 7-ZSTar 26.05.1 přidal do `LocalMachine\TrustedPeople`, pokud tam ještě je. Ve Windows 10 a Windows 7 instalační program nedělá nic z toho: balíček neregistruje a nabídku zajišťuje samotná klasická registrace.

**Přepracovaná nabídka Windows 11.** Windows 11 postupně zavádí novou kontextovou nabídku (od aktualizace z října 2026, KB5127936), která položky třetích stran uvádí v *Nastavení > Personalization (Přizpůsobení) > Context menu (Kontextová nabídka) > App extensions (Rozšíření aplikací)* a novou položku nechává **vypnutou** – 7zSTAR by pak byl v podnabídce *App extensions* místo na první úrovni. Instalační program tam 7zSTAR pro instalující účet jednou zapne: pokud ho vypnete, oprava nebo upgrade 7zSTAR ho nechá vypnutý. Odinstalace odstraní toto nastavení spolu s balíčkem. Chcete-li ho změnit sami, otevřete tuto stránku – nebo spusťte `start ms-settings:personalization-contextmenu-extensions`, což ji otevře u *App extensions* – a rozbalte seznam.

Pokud balíček nechcete vůbec, odmítněte jen tuto část a vše ostatní si ponechte:

```
msiexec /i 7zSTAR-<version>-<arch>.msi SPARSE=0
```

Pak dostanete jen klasickou nabídku, takže ve Windows 11 je položka 7zSTAR v kontextové nabídce pod *Zobrazit další možnosti*. Zapnutí položky první úrovně později má dva kroky, protože balíček se do počítače umístí jednou, ale registruje se pro každý účet zvlášť:

1. Správce, jednou pro počítač, v PowerShellu spuštěném jako správce:

   ```
   powershell -ExecutionPolicy Bypass -File "C:\Program Files\7zSTAR\Setup-ShellIntegration.ps1" -Stage
   ```

2. Každý účet, který položku chce, ve svém **vlastním, běžném** PowerShellu (ne „Spustit jako správce“):

   ```
   powershell -ExecutionPolicy Bypass -File "C:\Program Files\7zSTAR\Setup-ShellIntegration.ps1" -Register
   ```

Krok 2 neprovádějte z PowerShellu správce otevřeného s heslem někoho jiného: registrace platí pro toho, kdo skript spouští, takže by proběhla pro účet správce a standardní účet by stále měl jen klasickou nabídku.

Chcete-li to pro jeden účet vrátit, spustí tento účet ve svém vlastním PowerShellu:

```
powershell -ExecutionPolicy Bypass -File "C:\Program Files\7zSTAR\Setup-ShellIntegration.ps1" -Unregister -ForgetMenuChoice
```

Pokud má balíček stále zaregistrovaný jiný účet, zůstane pro něj v počítači. Pokud šlo o poslední účet, Windows balíček z počítače odstraní (vyzkoušeno ve Windows 11 26H2) a než ho bude moci některý účet znovu zaregistrovat, musí správce ještě jednou provést krok 1 – nebo 7zSTAR opravit. Chcete-li ho odebrat všem účtům najednou, spustí správce stejný skript s `-Unstage`; odinstalace 7zSTAR to udělá také.

Registrace balíčku je pro každého uživatele zvlášť a instalační program ji spouští jen pro toho, kdo instaloval. Dva důsledky:

- Druhý účet na stejném počítači dostane jen klasickou nabídku, dokud nespustí tentýž skript s `-Register`. Správce není potřeba, dokud je balíček v počítači – tedy dokud je pro něj zaregistrován alespoň jeden účet, jako je instalující účet po běžné instalaci (vyzkoušeno se standardním účtem). Jinak `-Register` ve svém protokolu uvede, že balíček není v počítači umístěn, a správce nejdřív provede krok 1.
- Odinstalace odstraní balíček z počítače pro všechny účty, ale nastavení *App extensions* odstraní jen tomu, kdo odinstaluje.

**Známé omezení: položka první úrovně se zaregistruje jen tehdy, když instalace běží v interaktivní, přihlášené relaci.** Instalace `.msi` pro všechny uživatele ze vzdálené nebo neinteraktivní relace – přes SSH nebo tichým nasazením z nástroje pro správu – sice hlásí úspěch, ale balíček pro Windows 11 se neregistruje, takže se objeví jen klasická nabídka pod *Zobrazit další možnosti*. V testu skončil `msiexec /i ... /qn` z relace SSH (relace 0) s kódem 0, zatímco `Setup-ShellIntegration.ps1` ohlásil `registration failed: 0x80070005` (Přístup byl odepřen.); stejné `.msi` nainstalované z konzolové relace správce se zaregistrovalo normálně. Od verze 26.06.1 to protokol `%TEMP%\7zSTAR-shell-setup.log` instalujícího účtu výslovně uvádí. To, co instalační program udělal jako SYSTEM – odstranění starých certifikátů, umístění balíčku do počítače –, je v samostatných souborech `C:\Windows\Temp\7zSTAR-shell-setup-*.log`, po jednom na krok, které může číst jen správce. Chcete-li položku přidat dodatečně, přihlaste se tímto účtem na ploše a 7zSTAR opravte (*Nastavení > Aplikace > Nainstalované aplikace*, 7zSTAR, *Upravit*, *Repair*; nebo `msiexec /fa 7zSTAR-<version>-<arch>.msi`), případně spusťte výše uvedený skript s `-Register` v PowerShellu tohoto účtu. Vyzkoušeno s `msiexec /fa` z konzolové relace: balíček, který instalace přes SSH nezaregistrovala, se zaregistroval.

`-Status` vypíše, co je a co není na místě; spuštěný se zvýšenými právy i to, zda je balíček v počítači a pro které účty.

### Balíček pro jednoho uživatele

`7zSTAR-<version>-<arch>-user.msi` se instaluje jen pro aktuální účet do `%LOCALAPPDATA%\Programs\7zSTAR`, bez výzvy Řízení uživatelských účtů (UAC). Vše, co registruje, jde pod `HKCU`; balíček nezapisuje nic do `HKLM` (kromě vlastní evidence Instalační služby systému Windows). Co nedělá tak, jak to dělá balíček pro celý počítač:

- **Žádná nabídka první úrovně ve Windows 11.** Ve Windows 11 je 7zSTAR v kontextové nabídce pod *Zobrazit další možnosti*. Položka první úrovně vyžaduje, aby balíček do počítače umístil správce – Windows tento nepodepsaný balíček nepřijme od nikoho jiného –, proto ji balíček pro jednoho uživatele vynechává.
- **Vždy jen jeden ze dvou na počítač.** Každý balíček odmítne instalaci, dokud je nainstalován ten druhý; jeden odinstalujte, než nainstalujete druhý. Balíček pro celý počítač vidí jen kopii pro jednoho uživatele u účtu, který ho spouští, takže instalace pro jednoho uživatele u jiného účtu se nezjistí.
- **Zásady skupiny mohou jeho nabídku skrýt.** Kde je nastaveno `EnforceShellExtensionSecurity`, Průzkumník souborů načítá jen rozšíření shellu uvedená pod klíčem *Approved* platným pro celý počítač, do kterého instalace pro jednoho uživatele zapisovat nemůže, takže se kontextová nabídka neobjeví. Tam použijte balíček pro celý počítač.
- **Vymazání formátu v Nástroje > Možnosti > Systém také odebere nabídku 7zSTAR pro tento formát.** Když tam formát vymažete (klikejte na jeho buňku, dokud není prázdná, pak OK), správce souborů smaže celé klíče `HKCU\Software\Classes\.<ext>` a `7zSTAR.<ext>` – a u instalace pro jednoho uživatele tyto klíče obsahují i to, co balíček zaregistroval pro Nastavení > Aplikace > Výchozí aplikace a seznam *Otevřít v programu*. 7zSTAR pak pro daný formát ze seznamu *Otevřít v programu* zmizí a Výchozí aplikace pro něj ukazují prázdnou položku. Oprava instalace ho vrátí (spusťte `.msi` znovu a zvolte *Repair*). Lepší je přiřazovat typy souborů ve Výchozích aplikacích, ne ve správci souborů. Balíček pro celý počítač má stejné slabé místo na jednom místě, popsaném níže u přidružení souborů.

### Přidružení souborů a co s nimi dělá odinstalace

**Nastavte je v Nastavení > Aplikace > Výchozí aplikace.** Ve Windows 11 tam zadejte 7zSTAR a zobrazí se všechny formáty, které umí otevřít, k přiřazení. Ve Windows 10 je 7zSTAR na té stránce uveden v části *Set defaults by app* (Nastavit výchozí aplikace podle aplikace), kde *Manage* (Spravovat) zobrazí jeho formáty. Windows 7 aplikaci Nastavení nemá: 7zSTAR je tam uveden v části Ovládací panely > Výchozí programy > *Nastavit výchozí programy*, což je to, co v této příručce za tamní *Výchozí aplikace* stojí. Přiřazování formátů z těchto dvou stránek nebylo testováno. Instalační program registruje 7zSTAR jako aplikaci pro funkci Výchozí programy – ProgID pro každý formát s jeho ikonou a příkazem otevření, položku v seznamu *Otevřít v programu* u každé přípony a blok Capabilities, který Windows čte – ale záměrně si nenárokuje žádný typ souboru: který program otevírá vaše archivy, je vaše rozhodnutí, a právě to udržuje 7zSTAR a oficiální 7-Zip navzájem z cesty. Windows může formát poslat do 7zSTAR i samo, když žádný jiný program nenabízí jeho otevření: na testovaných počítačích s Windows 10 a Windows 7, kde `.7z` nikdo jiný neregistroval, ukázal soubor `.7z` ikonu 7zSTAR a po dvojitém kliknutí se v něm otevřel, aniž by se Windows ptal, který program použít.

**Nástroje > Možnosti > Systém ve správci souborů většinou ve Windows 11 nefunguje**, a to je pravidlo Windows, ne zdejší chyba. Zapisuje ProgID `7zSTAR.<ext>` do `HKCU\Software\Classes` a pro každou příponu, kterou počítač už zná – a každý formát archivu ano – ho Windows 11 ignoruje: `AssocQueryString` odpoví `Unknown` a Průzkumník souborů vykreslí prázdnou obecnou ikonu. Respektuje místo toho klíč `UserChoice` opatřený hashem, který dokáže spočítat jen Windows, a proto je tam jedinou cestou rozhraní Nastavení. Žádná aplikace takový klíč zapsat nemůže: ani 7zSTAR, ani 7-Zip, ani žádný instalační program. Windows 10 a Windows 7 se při testování chovaly jinak: jakmile byly `.7z` a `.zst` nastaveny ve správci souborů a nebyl pro ně vybrán žádný jiný program, `AssocQueryString` vrátil pro oba `7zFM.exe`.

**Vymazání formátu ve sloupci *Všichni uživatelé* odebere vlastní registraci balíčku pro celý počítač pro tento formát.** Tento sloupec zapisuje do `HKLM\Software\Classes`, kde balíček pro celý počítač uchovává ProgID a položky *Otevřít v programu*, které nabízí, a vymazání tamního formátu (což vyžaduje správce souborů spuštěný příkazem „Spustit jako správce“) smaže tyto klíče celé – pro každý účet. Oprava instalace obnovila stejné klíče u balíčku pro jednoho uživatele; u tohoto balíčku to měřeno nebylo.

**Ikona, která zůstává prázdná po jakékoli změně,** může být také mezipaměť ikon Průzkumníka souborů, která si nevšimne, že byla nahrazena knihovna DLL, kterou už uložila; `ie4uinit.exe -show` ji spolehlivě nevyčistí. Zavřete Průzkumníka souborů, smažte `%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db` a spusťte ho znovu.

**Odinstalace odebere přidružení, na která dosáhne** – ProgID `7zSTAR.*` patřící tomu, kdo odinstalovává, a jen typy souborů, které na ně stále ukazují, takže formát mezitím předaný jinému programu zůstane nedotčen. Odinstalace balíčku pro celý počítač také ponechá ProgID, který otevírá kopii 7zSTAR jinde, jež stále existuje – přenosnou z `.zip`, nastavenou vlastním **Nástroje > Možnosti > Systém** té kopie. Balíček pro jednoho uživatele to nedokáže: jeho ProgID jsou tytéž klíče `HKCU` (viz *Balíček pro jednoho uživatele* výše) a odinstalace je odebere, ať je naposledy zapsal kdokoli. Jejich ponechání by nasměrovalo tyto typy na ProgID, jehož ikona a příkaz jsou smazaný spustitelný soubor, což znamená prázdnou ikonu a chybu při dvojitém kliknutí. Přidružení jiných účtů jsou mimo dosah; ty si mohou vyčistit sama příkazem `Setup-ShellIntegration.ps1 -RemoveAssociations`, než program zmizí. `msiexec /x ... KEEPASSOC=1` to přeskočí a upgrade to nedělá nikdy.

**Známé omezení: ostatní účty si ponechají přidružení, která si samy nastavily.** Odinstalace balíčku pro celý počítač vyčistí jen to, co účet provádějící odinstalaci nastavil ve svém vlastním sloupci (jehož záhlaví tvoří název účtu) pod **Nástroje > Možnosti > Systém** ve správci souborů. Každý jiný účet, který tam přidružení nastavil, si je ponechá a ta budou ukazovat na odebraný program, takže dvojité kliknutí na soubor `.7z` se Windows zeptá, který program použít. Každý účet by si měl svá vyčistit **před** odinstalací příkazem

```
powershell -ExecutionPolicy Bypass -File "C:\Program Files\7zSTAR\Setup-ShellIntegration.ps1" -RemoveAssociations
```

který odebere jen položky 7zSTAR, nebo po odinstalaci typy znovu přiřadit v Nastavení > Aplikace > Výchozí aplikace. Ve správci souborů to znamená kliknout na každou buňku ve vlastním sloupci, která ukazuje 7zSTAR, dokud není prázdná, pak OK; nevybírejte všechny řádky a nemačkejte „+“, které použije jeden stav na všechny vybrané řádky, a tak vymaže i formáty, které patří jinému programu, například oficiálnímu 7-Zip.

Přidružení nastavená ve sloupci **Všichni uživatelé** se čištění při odinstalaci vůbec nedotkne a zůstanou ukazovat všechny účty na odebraný program. Správce, který nějaká nastavil, by měl tyto buňky vymazat ze správce souborů spuštěného příkazem „Spustit jako správce“, pak OK, před odinstalací; `-RemoveAssociations` tento sloupec nezasáhne. Vymazání těsně před odinstalací je neškodné, i když tam smaže vlastní registraci balíčku (viz výše), protože ji odinstalace stejně odebere. Balíček pro jednoho uživatele problém s ostatními účty nemá a oficiální 7-Zip se chová stejně.

## Jazyky

Každý balíček obsahuje překlady původního projektu, přes 90 jazyků. Vyberte jeden v **Nástroje > Možnosti > Jazyk**; MSI také umožňuje je při nastavení *Custom* vynechat. 7zSTAR se při prvním spuštění pokusí řídit jazykem systému, ale toto zjišťování to vzdá a zůstane u angličtiny, když se nastavení „Jazyk pro programy nepodporující kód Unicode“ a „Místní formát“ ve Windows rozcházejí – ruční výběr jazyka funguje vždy.

Řetězce, které 7zSTAR přidal sám – pole pro úroveň zstd a slovník, názvy nových formátů archivů – nemají překlad původního projektu a zůstávají anglicky. Výjimkou jsou tlačítka **Podpořit** a **Web** v dialogu O programu 7zSTAR: 67 z 92 jazyků má pro každou položku překlad, ostatních 25 zobrazuje angličtinu (`Lang/UPSTREAM.md` je vyjmenovává). Překlady jsou převzaté, nevznikají zde: viz [Lang/UPSTREAM.md](../../Lang/UPSTREAM.md).
