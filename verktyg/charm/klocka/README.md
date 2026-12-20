# Butlern på Galaxy Watch Active

För SM-R500 med Tizen 5.5 och rund skärm på 360 × 360. Appen använder klockans mikrofon och telefonens taligenkänning. Telefonen behöver kunna nå Butlern.

## Kom igång

1. Öppna Butlern på klockan. Tryck på klockikonen i sidomenyn på iPhone eller öppna `butlern://charm` i Safari.
2. Slå på **Lyssna efter charmen**. Tillåt Bluetooth och taligenkänning om du vill använda dem.
3. När klockan visar **Håll in och prata**, håll in skärmen eller den övre bakåtknappen. Tillåt mikrofonen första gången och håll sedan in igen.
4. Prata efter vibrationen. Släpp när du är klar. En fråga kan vara högst 24 sekunder.
5. Texten visas på klockan. Du kan bläddra med svep eller tryck. Ljudet spelas i telefonen eller hörlurarna. Ett kort tryck på bakåtknappen går tillbaka.

## Om klockan inte hittas

Prova **Sök på nytt** i telefonen med klockappen öppen. Om telefonen läser upp svaret och klockan står kvar på **Tänker**, tryck på texten för att sluta vänta. Efter en installation kan du behöva stänga och öppna Butlern på klockan en gång och sedan välja **Sök på nytt** i mobilen. Om ljudfunktionen fortfarande saknas kan du vända på anslutningen.

1. Välj **Anslut från klockan** i telefonen och håll den sidan öppen.
2. Tryck på **Sök iPhone** på klockan.
3. Kontrollera att samma fyra siffror visas på båda skärmarna. Bekräfta först i telefonen och sedan på klockan. Om siffrorna skiljer sig ska du avbryta med **Sök på nytt**.
4. Vid bruten anslutning kan du behöva göra om stegen.

## Bygge

Kör `pwsh -File verktyg/charm/klocka/bygg.ps1 -Profil PROFILNAMN` från projektets rot på Windows med Tizen Studio och verktygen för IoT Headed 5.5 ARM. Ersätt PROFILNAMN med en befintlig profil i Tizen Studio. Bygget skapar ett signerat paket under `build/klocka`. Det ändrar inga signeringsinställningar. Installera endast på den avsedda klockan via SDB.

## Test utan klocka

Från den här mappen kan en C99-kompilator bygga ljud- och bildtestet med `cc -std=c99 -Iinc src/voice.c src/flock.c test/prov.c -lm -o prov`. Kör sedan `./prov`.

## Bluetooth

Normalt är klockan en charm enligt `App/Charm.swift`. Den sänder IMA ADPCM, 16 kHz mono, med ett startpaket, numrerade ljudpaket och ett slutpaket. Telefonen skriver tillbaka T för tal, S för svar och F för fel.

Reservvägen använder `App/CharmReceiver.swift` med telefonen som Bluetooth-server. P visar jämförelsesiffror och R betyder att telefonen har godkänt anslutningen. Efter lokal bekräftelse använder klockan samma ljudformat. Små bokstäver anger att fler delar av en text kommer. Klockan visar upp till 511 byte av en text och tar bort eventuella ofullständiga UTF-8-tecken i slutet.
