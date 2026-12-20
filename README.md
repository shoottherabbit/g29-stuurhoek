# G29 Stuurhoek

Kleine lokale app om het **draaibereik**, de **wrijving** en de **centreerveer** van een Logitech G29 in te stellen op macOS, zonder G HUB. Handig voor Trackmania via CrossOver.

Niet gelieerd aan Logitech. Gebruik op eigen risico: het stuur kan bewegen bij het toepassen van instellingen, houd het dan niet vast.

## Wat het doet
- Webpagina op `http://127.0.0.1:8029` (alleen lokaal bereikbaar) met schuiven voor draaibereik (40–900°), wrijving en centreerveer, plus een kalibratietest.
- Slaat je instellingen op in `settings.json` en zet ze automatisch terug zodra het stuur (opnieuw) verschijnt.
- Optioneel een Mac-app (venster om de pagina) en autostart via een LaunchAgent.

## Belangrijk om te weten
- Schrijven naar het stuur werkt alleen via HID-interface 0 en met een leidend report-ID `0x00`. Open het stuur dus op pad, niet op VID/PID, anders faalt het met `IOHIDDeviceSetReport 0xE0005000`.
- Het stuur kan zijn ingestelde hoek niet teruggeven. Meet het zelf, bijvoorbeeld bij welke stand een stuuras 100% haalt.
- De "Gevoeligheid" uit G HUB is software; daar bestaat geen stuurcommando voor, die schuif staat uitgegrijsd.
- De live stuurstand (Gamepad API) werkt niet in elke browser of in het appvenster.
- Commando's zijn afgeleid van de Linux-driver en `g29py`; getest op één G29, niet op andere modellen.

## Starten
```bash
python3 -m venv .venv
./.venv/bin/pip install hidapi
./start.command            # of: ./.venv/bin/python server.py
```
Open daarna http://127.0.0.1:8029. Sluit G HUB eerst af, anders kan het je instellingen overschrijven.

## Mac-app bouwen (optioneel)
```bash
./build_app.sh             # maakt "G29 Stuur.app"; heeft Xcode command line tools nodig
```
Het icoon wordt getekend uit `appsrc/wheel.svg`.
`./build_app.sh` maakt de zelfstandige app (Swift, `appsrc/`). `server.py` is de oorspronkelijke Python-versie, handig voor ontwikkelen of als je het stuur zonder app wilt aansturen.

## Downloaden (dmg)
Onder **Releases** staat `G29-Stuur.dmg`. Sleep de app naar Programma's. Niet door Apple ondertekend: klik de eerste keer met rechts en kies Open.
Vanaf 1.3 heeft de app niets extra's nodig (geen Python, geen Xcode command line tools, geen internet): hij praat zelf met het stuur. Instellingen worden alleen teruggezet zolang de app open is. De app update zichzelf via Sparkle.
`./make_dmg.sh` bouwt de dmg opnieuw.

## Licentie
Nog niet gekozen.
