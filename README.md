# Tether

App de barra de menú para macOS que conecta teléfonos Android a `adb` por
**Depuración inalámbrica** (Wireless debugging, Android 11+). Muestra todos los
dispositivos con su estado, vincula los nuevos por QR o por código, abre la pantalla
espejo, restablece la red cuando el teléfono se queda sin internet por un proxy de
depuración y revisa con semáforos que todo lo necesario esté en orden.

- Versión actual: **3.0** (rediseño en SwiftUI con Liquid Glass)
- Antes se llamaba **PixelConnect** (hasta la 2.1). Bundle id `local.tether`.
- Plataforma: **macOS 26 Tahoe o más nueva**, Apple Silicon e Intel según compile Xcode
- Lenguaje: Swift 6 + SwiftUI, proyecto generado con XcodeGen, sin dependencias
- Diseño: mismo sistema que Calendar Bar (vidrio, tarjetas, píldoras, animaciones que respetan
  Reducir movimiento) con paleta propia **petróleo**: `#13303A` `#2F6F7E` `#7FBFCB` `#E1EEF1`

---

## Menú

Una ventana de vidrio de 340 pt que sale del ícono de la barra:

- **Encabezado:** "Tether", resumen ("1 conectado · 1 en la red") y botón para buscar otra vez
  (gira mientras escanea).
- **Avisos:** si falta adb, una tarjeta con *Copiar brew install* y *Descargar*. Los errores
  salen como tarjeta dentro del menú (sin alertas aparte) y los éxitos como una píldora que se va sola.
- **Dispositivos:** una tarjeta por teléfono con su punto de estado. Al tocarla se abre con sus acciones:

| Punto | Estado | Acciones |
|---|---|---|
| verde | Conectado (Wi‑Fi o USB) | Ver pantalla · Restablecer red… · Desconectar (si tiene transporte Wi‑Fi) o *Pasar a Wi‑Fi* (si va solo por USB y anuncia su puerto) |
| contorno | Disponible en la red (vinculado, anunciado por Bonjour) | Conectar |
| ámbar | Sin autorizar | Explica qué tocar en el teléfono · Desconectar |
| rojo | Sin respuesta | Desconectar |

  *Restablecer red…* pide confirmación dentro de la misma tarjeta, con la casilla de borrar
  certificados (su valor inicial se elige en Ajustes).
- **Conectar dispositivo nuevo**, **Abrir al iniciar sesión**, **Ajustes…** (con un punto si la
  verificación tiene avisos) y **Salir**.

### Animaciones
Las tarjetas entran escalonadas (20 ms), se abren con resorte, el punto de estado lanza un pulso
al conectarse y late mientras hay una operación, y las ondas del ícono de la barra laten por turnos
mientras se conecta. Con **Reducir movimiento** todo cambia sin animación.

### Ícono de la barra
Plantilla dibujada en código (`StatusIcon`), cuatro estados: sin conexión (contorno, ondas tenues),
conectado (relleno), conectando (ondas que laten) y falta algo (admiración, cuando no hay adb).

## Conectar dispositivo nuevo
Ventana con control segmentado **Código QR / IP y código**. Las dos pestañas usan el mismo ciclo
de fondo: cada ~1.5 s busca servicios `_adb-tls-pairing._tcp`. Si encuentra el del QR, vincula; si
encuentra otro, llena la IP:PUERTO. Después de `adb pair` saca el número de serie del `guid=`,
espera a que el teléfono anuncie su puerto de conexión y corre `adb connect`.

## Ajustes
- **General:** abrir al iniciar sesión, valor inicial de "borrar también certificados",
  dispositivos recordados (con *Olvidar*) y *Detener adb*.
- **Verificación:** un semáforo general y uno por revisión, cada una con su arreglo:

| Revisión | Verde | Amarillo / rojo y arreglo |
|---|---|---|
| adb instalado | versión y ruta | rojo: *Copiar brew install* |
| Una sola versión de adb | sin copias distintas | amarillo si hay copias con versiones distintas (se reinician el servidor una a otra) |
| Servidor de adb | corriendo en 5037 | amarillo: *Encender* |
| Teléfonos conectados | conectados y autorizados | amarillo si hay sin autorizar, rojo si hay sin respuesta |
| Proxy del teléfono | sin proxy global | amarillo: *Quitar proxy* |
| Red local | se ve algún teléfono por Bonjour | amarillo: *Abrir permisos* (Red local) |
| scrcpy | versión y ruta | amarillo: *Copiar brew install* |

## Ver pantalla (espejo)
Usa **scrcpy**: `scrcpy -s <serial> --window-title <nombre> --stay-awake` con `ADB=<el adb de la
app>`. Una ventana por dispositivo. Si scrcpy falla en los primeros 10 s, el menú muestra las
últimas líneas de su salida.

## Restablecer red
Borra `global_http_proxy_*` y `global_proxy_pac_url`, pone `http_proxy` en `:0`, corre
`adb reverse --remove-all` y revisa que el proxy haya quedado vacío. Con la casilla marcada,
enciende la pantalla y abre **Borrar credenciales** (`com.android.credentials.RESET`): Android no
deja borrar certificados de usuario por adb sin root. Ojo: borra **todos** los de usuario.
No cubre el proxy configurado por red Wi‑Fi ni el DNS privado.

---

## Compilar

Una vez: `cp Secrets.example.xcconfig Secrets.xcconfig` y pon tu Team ID (el de tu Apple ID en Xcode).

```bash
pkill -x Tether; ./build.sh && open ~/Applications/Tether.app
```

`build.sh` corre `xcodegen generate`, compila en Release, instala en `~/Applications/Tether.app`
y crea `build/Tether-<versión>.dmg`. La versión está en `MARKETING_VERSION` de `project.yml`.
Para trabajar en Xcode: `xcodegen generate && open Tether.xcodeproj`.

**Vitrina de diseño (solo Debug):** `Tether.app/Contents/MacOS/Tether -showcase` abre una ventana
real por pantalla (menú, ocupado, confirmar restablecer, sin adb, vincular, Ajustes) en claro y
oscuro con datos de ejemplo, sin tocar adb.

**Probar con adb real sin abrir el menú (solo Debug):** `Tether.app/Contents/MacOS/Tether -live` abre el
menú y la verificación reales en ventanas normales.

**Probar la lógica sin interfaz:** todo `Tether/Core` es Foundation puro:

```bash
printf 'for d in DeviceScanner().scan() { print(d.name, d.state) }\nfor c in Diagnostics.run() { print(c.level, c.title, c.detail) }\n' > /tmp/main.swift
swiftc -swift-version 6 -o /tmp/h Tether/Core/*.swift /tmp/main.swift && /tmp/h
```

## Archivos

```
Tether/
├── project.yml              # XcodeGen (macOS 26, Swift 6, concurrencia estricta)
├── build.sh                 # genera, compila, instala y crea el DMG
├── scripts/make_icon.swift  # dibuja el ícono de la app en Assets.xcassets
└── Tether/
    ├── App/       TetherApp (escenas), AppModel (estado y acciones), Showcase (vitrina Debug)
    ├── Core/      Device, Shell (procesos con límite de tiempo), Tools, ADB, Bonjour,
    │              DeviceScanner + Names, Diagnostics (semáforos)
    ├── Design/    DesignTokens (paleta petróleo), Motion, GlassComponents
    ├── Menu/      MenuView, DeviceCard, MenuBarLabel + StatusIcon
    ├── Pairing/   PairingView + PairingModel
    ├── Settings/  SettingsView (General y Verificación)
    └── Resources/ Assets.xcassets (AppIcon, AccentColor)
```

## Bugs corregidos en la 3.0
1. **adb sin límite de tiempo:** un `adb` colgado (por ejemplo `connect` a un teléfono que se fue
   de la red) congelaba el escaneo para siempre. Ahora todo pasa por `Shell.run` con timeout.
2. **scrcpy se podía bloquear:** nadie leía su salida y, al llenarse el pipe en sesiones largas,
   scrcpy se quedaba esperando. Ahora se drena mientras corre (`MirrorSession`).
3. **El menú se rehacía cada 5 s estando abierto** y cerraba los submenús. Con SwiftUI solo cambia lo
   que cambió.
4. **Carrera de datos en las rutas de adb/scrcpy** (se escribían en el hilo principal y se leían en
   segundo plano). Ahora van en un `Mutex`.
5. **Identidad equivocada al reutilizarse un ip:puerto:** la caché de info por transporte nunca se
   limpiaba. Ahora se olvida lo que ya no está en `adb devices`.
6. **Con USB y Wi‑Fi a la vez se escondía Desconectar:** "USB" lo decidía el primer transporte.
   Ahora solo es USB si todos lo son.
7. **Después de vincular sin número de serie se conectaba al primer teléfono que se viera,** aunque
   fuera otro. Ahora solo si hay uno solo.
8. **Desconectar mandaba `adb disconnect` también al serial USB** (fallaba en silencio). Ahora solo a
   los transportes Wi‑Fi.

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

## Limitaciones conocidas e ideas

- Solo usa IPv4.
- *Restablecer red* no quita el proxy configurado por red Wi‑Fi ni el DNS privado.
- *Borrar credenciales* de Android borra **todos** los certificados de usuario.
- Firmada con Apple Development (Apple ID gratis), sin notarización (para eso hace falta Developer ID + `notarytool`).
- Ideas: notificar cuando se pierda una conexión, reconectar solo cuando un teléfono conocido
  reaparezca, grabar la pantalla (`scrcpy --record`), o capturas de pantalla.

---

## Handoff para agentes

- **Ubicación:** `~/Documents/GitHub/Tether/` (repo `javierpe/Tether`). Proyecto personal independiente.
- **Idioma:** interfaz y mensajes en español.
- **Diseño:** el mismo sistema que Calendar Bar (`~/Documents/GitHub/calendar-bar`) con paleta
  petróleo propia, elegida para distinguir las dos apps. Toda animación pasa por `Motion` y se apaga
  con Reducir movimiento. Avisos dentro del menú, no notificaciones ni alertas.
- **Preferencias del usuario:** nombres genéricos ("Restablecer red", no "Quitar Charlot").
  Un solo PR o PRs apilados, nunca varios en paralelo contra main.
- **Hilos:** todo lo que llama a `ADB`, `Bonjour`, `DeviceScanner` o `Diagnostics` bloquea y va en
  `AppModel.background` (GCD); el estado se toca solo en el main actor.
- **No ejecutar *Restablecer red* en el teléfono del usuario sin preguntar:** le quita el proxy de
  Charlot si lo está usando y puede abrir la pantalla de borrar credenciales.
- **Probado con un Pixel 9 Pro XL real (2026-12-08):** USB, conectar por Wi‑Fi, Ver pantalla (una sola
  ventana aunque se toque dos veces), Desconectar y la verificación con todo en verde.
- **Pendientes:** vincular por QR y por código, *Pasar a Wi‑Fi* con el cable puesto, el diálogo de
  borrar credenciales y varios dispositivos a la vez.
