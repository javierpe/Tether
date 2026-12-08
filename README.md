# Tether

App de barra de menú para macOS que conecta teléfonos Android a `adb` por
**Depuración inalámbrica** (Wireless debugging, Android 11+). Muestra todos los
dispositivos con su estado, vincula los nuevos por QR o por código, abre la pantalla
espejo y restablece la red cuando el teléfono se queda sin internet por un proxy de
depuración. Se hizo para un Google Pixel, pero sirve para cualquier Android.

- Versión actual: **2.2**
- Antes se llamaba **PixelConnect** (hasta la 2.1). Se renombró porque "Pixel" es marca de Google y la app sirve con cualquier Android. Desde la 2.2 el bundle id es `local.tether`; al migrar se copiaron los dispositivos recordados de `local.pixelconnect`.
- Plataforma: macOS 13 Ventura o más nueva, binario universal (Apple Silicon + Intel)
- Lenguaje: Swift + AppKit, un solo archivo, sin Xcode project ni dependencias de compilación
- Probada con un Pixel 9 Pro XL (Android 17) en macOS 27.2, con adb 37.0.3 y scrcpy 5.0.1

---

## Menú

```
⚠️ Falta adb ▸                 (solo si no encuentra adb)
⏳ Conectando Pixel…           (solo mientras corre una operación)
Dispositivos
  ● Pixel de Paco ▸            ← un renglón por dispositivo, con un punto de color de estado
      Pixel 9 Pro XL · Conectado por Wi‑Fi
      ─────
      Ver pantalla
      Restablecer red…
      ─────
      Desconectar
  ○ Otro teléfono ▸
      Disponible en la red
      Conectar
─────
Conectar dispositivo nuevo…
─────
✓ Abrir al iniciar sesión
Detener adb (kill-server)
Salir de Tether          ⌘Q
```

### Lista de dispositivos
- Nombre: **el nombre del dispositivo** (`settings get global device_name`, el que sale en
  Ajustes → Acerca del teléfono). Si no tiene, usa el modelo (`ro.product.model`). No hay
  nombres fijos en el código.
- Agrupa por **número de serie del hardware** (`ro.serialno`). Un teléfono puede tener varios
  transportes de adb a la vez (`ip:puerto`, el serial mDNS `adb-<serie>-xxxx._adb-tls-connect._tcp`
  o USB), pero sale una sola vez.
- Recuerda nombre y modelo por número de serie en UserDefaults (`knownDevices`). Así un
  teléfono **disponible pero no conectado** se ve con su nombre y no con su número de serie.

| Punto | Estado | Acciones del submenú |
|---|---|---|
| 🟢 | Conectado (Wi‑Fi o USB) | Ver pantalla · Restablecer red… · Desconectar (solo Wi‑Fi) |
| ⚪ | Disponible en la red (vinculado, anunciado por Bonjour, sin conectar) | Conectar |
| 🟠 | Sin autorizar (hay que aceptar la depuración en el teléfono) | Desconectar |
| 🔴 | Sin respuesta (offline) | Desconectar |

El estado se actualiza cada 5 s y cada vez que se abre el menú (cada escaneo tarda unos 2 s,
casi todo en la búsqueda Bonjour). Si el servidor de adb está apagado (puerto 5037 cerrado),
**no lo arranca** solo para consultar. El ícono de la barra se rellena si hay al menos un
dispositivo conectado, y el tooltip lista los conectados.

### Conectar dispositivo nuevo…
Una sola ventana con dos pestañas:
- **Código QR:** el teléfono escanea el QR (Depuración inalámbrica → *Vincular dispositivo con
  código QR*) y la app vincula y conecta sola.
- **IP y código:** con el teléfono en *Vincular dispositivo con código*, la IP:PUERTO se llena
  sola en cuanto la Mac lo encuentra. Escribes el código y le das *Vincular*.

Las dos usan el mismo ciclo de fondo: cada ~1.5 s busca servicios `_adb-tls-pairing._tcp`. Si
encuentra el del QR, vincula; si encuentra otro, llena el campo de IP. Después de `adb pair`
saca el número de serie del `guid=` de la respuesta, espera a que el teléfono anuncie su
puerto de conexión y corre `adb connect`.

### Ver pantalla (espejo)
El espejo de Android Studio (*Running Devices*) vive dentro del IDE y no se puede abrir solo.
La app usa **scrcpy** (gratuito, de código abierto), que hace lo mismo: ver y controlar la
pantalla con el mouse y el teclado.

Corre `scrcpy -s <serial> --window-title <nombre> --stay-awake` con `ADB=<el adb de la app>`,
para no mezclar versiones de adb. Lleva una ventana por dispositivo; si ya está abierta, no
abre otra. Si scrcpy falla en los primeros 10 s, la app muestra las últimas líneas de su salida.

### Restablecer red…
**Por qué el teléfono se queda sin internet:** Charlot (y otros proxys de depuración) ponen el
**proxy global** del teléfono en `127.0.0.1:8888` y crean un `adb reverse` del puerto 8888
hacia la Mac. Cuando el proxy de la Mac deja de correr o se pierde el reverse, el teléfono manda
todo a un proxy que no existe. **El certificado no corta la red**; el proxy sí.

La opción hace esto:
1. Borra `global_http_proxy_host`, `global_http_proxy_port`, `global_http_proxy_exclusion_list`
   y `global_proxy_pac_url`, y pone `http_proxy` en `:0` (equivale a "sin proxy" y aplica al momento).
2. `adb reverse --remove-all`.
3. Revisa que el proxy haya quedado vacío.
4. Si está marcado el check *"También borrar los certificados instalados por el usuario"*
   (viene marcado), corre `am start -a com.android.credentials.RESET`. Eso abre en el teléfono
   la pantalla de Android **"Borrar credenciales"**, que pide confirmar. Android **no** permite
   borrar certificados de usuario por adb sin root (`/data/misc/user/0/cacerts-added` da
   *Permission denied*); esta es la vía oficial. Ojo: borra **todos** los certificados y
   credenciales instalados por el usuario, no solo el del proxy.

Cosas que **no** cubre: el proxy configurado **por red Wi‑Fi** (en los ajustes de la red) ni el
DNS privado.

### Avisos de dependencias
Si falta algo, el menú lo dice en el lugar donde se usa, en vez de una notificación:
- **Falta adb:** primer renglón del menú, `⚠️ Falta adb ▸`. El resto de las opciones se deshabilitan.
- **Falta scrcpy:** en el submenú del dispositivo, *Ver pantalla* cambia a `Ver pantalla — falta scrcpy ▸`.

Cada aviso tiene un tooltip y un submenú que explica qué es, con *Copiar comando:
brew install …* y *Abrir página de descarga*. Las herramientas se vuelven a buscar cada vez
que se abre el menú, así que al instalarlas el aviso desaparece sin reiniciar la app.

Dónde busca: adb en `$ANDROID_HOME/platform-tools`, `$ANDROID_SDK_ROOT/platform-tools` y
`~/Library/Android/sdk/platform-tools`; adb y scrcpy en `/opt/homebrew/bin`, `/usr/local/bin`
y el `PATH` de la app. Las apps que se abren desde Finder tienen un PATH mínimo, por eso están
las rutas fijas.

### Generales
- **Abrir al iniciar sesión:** check con `SMAppService.mainApp`. La primera vez que se abre la
  app se activa sola (flag `didSetUpLaunchAtLogin`); después manda el check.
- **Detener adb:** `adb kill-server`; si en ~2 s sigue vivo, `pkill -9 -f "adb.*fork-server"`.
- **Salir** (⌘Q).

---

## Instalar

Abre `build/Tether-2.2.dmg` y arrastra la app a Aplicaciones.

- Se necesita **adb** (`brew install android-platform-tools` o Android Studio). **scrcpy** es
  opcional, solo para Ver pantalla (`brew install scrcpy`).
- La app tiene firma **ad-hoc, sin notarización**. La primera vez, macOS la bloquea: clic
  derecho → **Abrir**, o permitirla en Configuración → Privacidad y seguridad.
- Si macOS pide permiso de **Red local**, hay que permitirlo; sin eso Bonjour no ve los teléfonos.

---

## Compilar

```bash
pkill -x Tether; ./build.sh && open ~/Applications/Tether.app
```

`build.sh` hace todo esto:
1. Compila `Tether.swift` para arm64 y x86_64 (`-target …-apple-macos13`) y los une con `lipo`.
2. Corre `swift make_icon.swift build` para generar el iconset y lo convierte a `.icns` con `iconutil`.
3. Escribe `Info.plist` con `LSUIElement` (sin ícono en el Dock), `NSLocalNetworkUsageDescription`
   y `NSBonjourServices` (`_adb-tls-connect._tcp` y `_adb-tls-pairing._tcp`).
4. Firma ad-hoc.
5. Instala en `~/Applications/Tether.app`. No la cierra ni la vuelve a abrir: por eso el
   comando de arriba usa `pkill` y `open`.
6. Crea `build/Tether-<VERSION>.dmg` con un acceso directo a `/Applications`.

La versión está en `VERSION="…"` al inicio de `build.sh`. Para revisar solo tipos, rápido:
`swiftc -typecheck Tether.swift`.

---

## Archivos

```
Tether/
├── Tether.swift   # toda la app (~900 líneas)
├── make_icon.swift      # dibuja el ícono de la app (teléfono con </> y ondas, fondo verde)
├── build.sh             # compila, firma, instala y genera el DMG
├── README.md
└── build/               # salida (se borra y se regenera en cada build)
```

Secciones de `Tether.swift` (marcadas con `// MARK:`):

| Tipo | Responsabilidad |
|---|---|
| `Device` | Modelo: id (serie), nombre, modelo, estado, transportes, USB, dirección Bonjour. |
| `AppDelegate` | Status item; reconstruye el menú (`rebuildMenu`) en cada cambio; timer de 5 s; acciones. `perform(_:_:)` corre una operación en segundo plano con el aviso ⏳ y bloquea las demás mientras dura. Las acciones encuentran su dispositivo con `representedObject` = id. |
| `DeviceScanner` | Junta `adb devices` y Bonjour, agrupa por serie y guarda en caché la info de cada transporte (una sola llamada `adb shell` con serie, nombre y modelo). |
| `Names` | Nombre y modelo recordados por serie (UserDefaults). |
| `Tools` | Busca adb y scrcpy, arma los ítems de *falta X* y lanza scrcpy. |
| `ClosureMenuItem` | NSMenuItem con closure (para copiar el comando o abrir la URL). |
| `StatusIcon` | Ícono plantilla de la barra (teléfono con ondas) y puntos de color de estado. |
| `PairingWindow` | Ventana *Conectar dispositivo nuevo* (pestañas QR / IP y código) y su ciclo de fondo. |
| `Bonjour` | `NetServiceBrowser` + `NetService.resolve` en un RunLoop del hilo que lo llama. **Bloquea**: siempre en segundo plano. `settle: nil` espera todo el timeout (para encontrar varios dispositivos). |
| `ADB` | Comandos: `transports`, `connect`, `pair`, `connectPaired`, `resetNetwork`, `killServer`, `isServerRunning`, `hardwareID(fromServiceName:)`. |

---

## Cosas que se descubrieron (importante para quien continúe)

1. **El mDNS integrado de adb no veía el teléfono.** `adb mdns services` salía vacío, pero
   `dns-sd -B _adb-tls-connect._tcp local.` sí lo veía. Por eso se descubre con **Bonjour de
   macOS** y a adb solo se le pasa `ip:puerto`. No regresar a `adb mdns services`.
2. **Hay dos puertos distintos:** el de vinculación (`_adb-tls-pairing._tcp`) solo existe con la
   pantalla de vinculación abierta. El de conexión (`_adb-tls-connect._tcp`) cambia cada vez que
   se activa Depuración inalámbrica.
3. **El nombre Bonjour trae el número de serie:** `adb-45221FDAS0082N-VKdlZ4` → serie
   `45221FDAS0082N`, el mismo valor que `ro.serialno`. Así se cruzan los dispositivos disponibles
   con los conectados.
4. `adb pair` puede fallar con `protocol fault (couldn't read status message)` cuando el código
   caducó. Con el código vigente funciona.
5. **Después de vincular, adb también conecta solo** (con un serial mDNS además del
   `ip:puerto`). *Desconectar* desconecta todos los transportes; se probó que después de
   desconectar adb **no** vuelve a conectar por su cuenta.
6. **No resolver el servicio de vinculación abriendo un TCP** (podría romper la sesión de
   pairing). Por eso se usa `NetService.resolve` y no `NWConnection`.
7. Formato del QR: `WIFI:T:ADB;S:<nombre>;P:<contraseña>;;` (el mismo de Android Studio). El
   nombre es `tether-xxxxxx`.
8. `NetService` está deprecado. Compila con warnings, pero funciona.
9. El ícono de la barra y el de la app son diseños propios, no el logo de Android.

---

## Qué está probado y qué no

| Funcionalidad | Estado |
|---|---|
| Escaneo: agrupa transportes por serie y muestra el nombre real | ✅ Pixel 9 Pro XL |
| Desconectar → aparece como *Disponible* con su nombre → Conectar | ✅ |
| Vincular con código (`adb pair`) | ✅ (con la misma lógica, desde la Terminal) |
| Ver pantalla (scrcpy con el adb de la app) | ✅ Abre y detecta el dispositivo |
| Detener adb y reconectar | ✅ |
| Ítems de inicio | ✅ Aparece en `sfltool dumpbtm` |
| Build universal + DMG | ✅ |
| Restablecer red (proxy + adb reverse) | ✅ Probado en el Pixel: quitó `127.0.0.1:8888` y el reverse, y el teléfono volvió a tener internet |
| Borrar credenciales (diálogo en el teléfono) | ⚠️ Android abre `CredentialStorage` (`Status: ok`), pero en la prueba la pantalla estaba apagada y no se vio. Desde la 2.1 la app enciende la pantalla antes de abrirlo. Falta confirmarlo con el teléfono desbloqueado. |
| **Vincular con QR** | ⚠️ No probado con el teléfono |
| Varios teléfonos a la vez | ⚠️ Solo había uno; la lógica de agrupado ya contempla varios |
| La ventana nueva y el menú en pantalla | ⚠️ No revisados visualmente por el agente |
| Avisos de *falta adb / scrcpy* | ⚠️ No probados quitando las herramientas |

**Cómo probar la lógica sin clics:** extraer el modelo y las secciones desde `Escaneo` hasta
el final y correrlas aparte:

```bash
{ echo 'import AppKit'; echo 'import CoreImage.CIFilterBuiltins'
  sed -n '/^\/\/ MARK: - Modelo/,/^\/\/ MARK: - App$/p' Tether.swift | sed '$d'
  sed -n '/^\/\/ MARK: - Escaneo/,/^let app = /p' Tether.swift | sed '$d'
  echo 'for d in DeviceScanner().scan() { print(d.name, d.state, d.transports, d.address ?? "-") }'
} > /tmp/harness.swift && swiftc -o /tmp/harness /tmp/harness.swift && /tmp/harness
```

Comandos útiles:
```bash
dns-sd -B _adb-tls-connect._tcp local.        # ¿macOS ve teléfonos? (Ctrl+C para salir)
dns-sd -B _adb-tls-pairing._tcp local.        # solo con la pantalla de vinculación abierta
adb devices -l
adb shell settings get global http_proxy      # ¿quedó un proxy puesto?
adb reverse --list
```

---

## Limitaciones conocidas e ideas

- Solo usa IPv4.
- *Restablecer red* no quita el proxy configurado por red Wi‑Fi ni el DNS privado.
- *Borrar credenciales* de Android borra **todos** los certificados de usuario.
- Sin notarización (para eso hace falta Developer ID + `notarytool`).
- No es repositorio git todavía (`git init`; agregar `build/` y `.DS_Store` a `.gitignore`).
- Ideas: notificar cuando se pierda una conexión, reconectar solo cuando un teléfono conocido
  reaparezca, grabar la pantalla (`scrcpy --record`), o capturas de pantalla.

---

## Handoff para agentes

- **Ubicación:** `~/Documents/GitHub/Tether/`. Es un proyecto personal **independiente**
  del repo de Rappi `ios-rappi-main`; las reglas de ese repo (L10n, DSCore, etc.) no aplican aquí.
- **Idioma:** la interfaz y los mensajes están en español (el usuario escribe en español).
- **Preferencias del usuario:** menú mínimo y claro; cada opción se pidió explícitamente.
  Para las opciones de red quiere nombres genéricos ("Restablecer red"), **no** "Quitar Charlot".
  Los avisos de algo que falta van **dentro del menú** (ítem con submenú y tooltip), no como notificación.
- **Flujo para cualquier cambio:** editar `Tether.swift`, subir `VERSION` en `build.sh`,
  `swiftc -typecheck`, luego `pkill -x Tether; ./build.sh && open ~/Applications/Tether.app`,
  probar con el harness y borrar el DMG viejo de `build/`.
- **Hilos:** todo lo que llama a `ADB`, `Bonjour` o `DeviceScanner` va en `DispatchQueue.global`;
  la UI se toca solo en el main. `refresh()` no corre si hay un escaneo en curso o una operación ⏳.
- **No ejecutar *Restablecer red* en el teléfono del usuario sin preguntar:** le quita el proxy de
  Charlot si lo está usando y abre la pantalla de borrar credenciales.
- **Pendientes:** probar QR, el diálogo de borrar credenciales con el teléfono desbloqueado y varios dispositivos con teléfonos reales, y
  revisar visualmente el menú y la ventana.
