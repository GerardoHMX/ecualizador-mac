<p align="center">
  <img src="docs/banner.svg" alt="Ecualizador: curva de ecualización de 10 bandas sobre el analizador de espectro" width="100%">
</p>

# Ecualizador para Mac

Ecualizador gráfico de 10 bandas para todo el sistema en macOS. Intercepta el audio de **cualquier app o navegador** (Spotify, Safari, Chrome, Brave, Zoom… o todo el sistema), lo ecualiza en tiempo real y lo envía a tus bocinas o audífonos, con analizador de espectro y medición de sonoridad en LUFS.

**Sitio web:** [gerardohmx.github.io/ecualizador-mac](https://gerardohmx.github.io/ecualizador-mac/) · **Descarga:** [Ecualizador.dmg](https://github.com/GerardoHMX/ecualizador-mac/releases/latest/download/Ecualizador.dmg)

<p align="center">
  <img src="docs/captura-principal.png" alt="Ventana principal: curva de 10 bandas, analizador de espectro, controles de sonido y medidores de nivel" width="100%">
</p>

## Funciones

- **Ecualizador gráfico de 10 bandas** ISO (31 Hz, 63 Hz, 125 Hz, 250 Hz, 500 Hz, 1 kHz, 2 kHz, 4 kHz, 8 kHz y 16 kHz) con **factor Q** global (0.1 – 18) y rango de ±6 a ±18 dB.
- **Modo avanzado** (botón *Avanzado* sobre la gráfica): hasta **20 bandas libres**, cada una con su tipo de filtro (campana, shelf de graves o agudos, corte de graves o agudos, notch), frecuencia, ganancia, Q propio y opción de apagarla sin borrarla. Arrastra los puntos en cualquier dirección; doble clic en un espacio vacío agrega una banda. La primera vez empieza con tu curva de 10 bandas (suena igual) y cada modo conserva su propia curva. Los presets y el modo automático también funcionan aquí: ajustan las 10 bandas base y respetan las que agregaste (si mueves una banda base, el automático se apaga).
- **Dos formas de editar**: arrastrando los puntos de la curva hacia arriba o abajo, o con los faders verticales. Doble clic en un punto lo regresa a 0 dB.
- **Graves, medios y agudos**: tres perillas de ±12 dB que se suman a la curva.
- **Cuatro controles independientes**, cada uno con su propio interruptor:
  - **Ecualizador**: presets por género musical (rock, pop, electrónica, hip-hop, reggaetón, regional mexicano, salsa, R&B, jazz, clásica, metal, acústico, blues, country, reggae y lo-fi), además de los generales.
    Con **Automático según la música**, la app escucha lo que suena y elige el preset: reconoce instrumentos y voces con el clasificador de sonidos de macOS (saxofón, acordeón, orquesta, guitarra eléctrica, sintetizador, rap…) y los combina con el balance de graves y agudos. Si detecta habla (podcasts, videos) usa el preset de diálogos. Todo se analiza en la Mac; la detección es aproximada y cambia de preset sólo tras varios segundos de evidencia.
  - **Efectos de sonido**: entornos acústicos tipo surround (sala de estar, estudio, club, sala de conciertos, cine, catedral, estadio y anfiteatro), con intensidad y amplitud estéreo.
  - **Audio espacial**: sonido 3D para audífonos, con dirección, altura y profundidad ajustables.
  - **Mejoras de audio**: refuerzo de graves, claridad, realce de voces y diálogos, y modo nocturno (compresión).
- **Volumen general hasta 200 %** (+12 dB de refuerzo, con un limitador de seguridad que evita la saturación), silencio y **balance izquierda/derecha**. Pulsa el porcentaje junto al volumen para verlos.
- **Volumen en HDMI y DisplayPort**: muchas pantallas no dejan que macOS cambie su volumen (las teclas no hacen nada). La app lo detecta, lo indica bajo *Salida* y permite controlarlo con su propio volumen o con ⌃⌥⌘↑ / ⌃⌥⌘↓ (requiere *Todo el sistema*).
- **Restablecer todo**: devuelve el sonido a los valores de fábrica (incluidos el volumen de cada app y el balance), sin tocar «Igualar sonoridad», el limitador, las apps interceptadas ni la salida.
- **Analizador de espectro** pre y post EQ, con retención de picos.
- **Tres vistas de la gráfica** (*Vista* sobre la gráfica): **Clásica**; **Barras RGB**, el espectro como barras de LED de rojo (graves) a violeta (agudos) con marca de pico; y **Neón**, una forma de onda de puntos espejada desde 0 dB con degradado rosa → azul y la curva con brillo. En todas se ecualiza igual, arrastrando los puntos.
- **Nivel y sonoridad**: objetivos de −14 LUFS, −16 LUFS, −18 dBFS, −6 dBFS, −23 LUFS y −10 LUFS; igualación automática de volumen, preamp con compensación de picos y limitador true peak.
- **Medidores**: LUFS momentáneo, a corto plazo e integrado (ITU-R BS.1770), true peak, RMS y picos L/R.
- **Volumen por app**: cada app que suena tiene su propio volumen (0–100 %) y botón de silencio en *Fuentes interceptadas*, como el mezclador de Windows. Se recuerda por app; *Todas las apps al 100 %* lo quita.
- **Por app o todo el sistema**, salida a cualquier dispositivo, presets e ícono en la barra de menús.
- **Comparación A/B**: dos memorias del ecualizador (curva, tono, preamp, Q y rango) para comparar dos versiones de tu sonido mientras suena la música. B empieza como copia de A; alterna con los botones **A** y **B**, desde la barra de menús o con ⌃⌥⌘C.
- **Ajustes por salida**: cada dispositivo (bocinas, audífonos, AirPods…) recuerda su propio sonido y se aplica solo al cambiar de salida.
- **Atajos de teclado globales** (funcionan aunque la ventana esté cerrada, con un aviso en pantalla):

  | Atajo | Acción |
  |---|---|
  | ⌃⌥⌘ E | Encender / apagar |
  | ⌃⌥⌘ B | Bypass (comparar con el original) |
  | ⌃⌥⌘ C | Comparar: alternar ajuste A / B |
  | ⌃⌥⌘ → / ← | Siguiente / anterior preset |
  | ⌃⌥⌘ A | Automático según la música |
  | ⌃⌥⌘ ↑ / ↓ | Subir / bajar volumen (pasos de 5 %, hasta 200 %) |
  | ⌃⌥⌘ M | Silenciar |
  | ⌃⌥⌘ O | Mostrar la ventana |

- **Abrir al iniciar sesión**, opcionalmente sólo en la barra de menús.
- **Quitar del Dock al cerrar** (activado por defecto): al cerrar la ventana la app sigue funcionando y sale del Dock; se abre desde el ícono de la barra de menús o con ⌃⌥⌘O y vuelve al Dock mientras la ventana está abierta.
- **Aviso de versiones nuevas**: revisa GitHub una vez al día (sólo el número de versión) y, si hay una nueva, muestra un botón **Versión X** en la barra superior con las novedades. **Instalar y reiniciar** la descarga, reemplaza la app y la vuelve a abrir con tus ajustes. También en *Ecualizador › Buscar actualizaciones…*.
- **Apariencia**: tema **oscuro**, **claro** o **automático** (como macOS) y **ventana translúcida** con opacidad ajustable (80 % por defecto). En el menú lateral (abajo), en *Ajustes › Apariencia…* (opacidad) o en la barra de menús › *Apariencia*.
- **Menú lateral por secciones** (Ecualizador, Efectos, Audio espacial, Mejoras, Nivel, Fuentes y Automatización), cada una con un punto de color cuando está en uso. Se contrae a sólo íconos con el botón de arriba y recuerda cómo lo dejaste. Abajo: **Cómo usar** (abre la guía del sitio), el **tema** y **Ajustes**.

<p align="center">
  <img src="docs/captura-controles.png" alt="Los cuatro controles: Ecualizador por género con modo automático, Efectos de sonido, Audio espacial y Mejoras de audio" width="80%">
</p>

## Cómo funciona

```
 Apps (Spotify, Safari, Chrome…)
        │
        ▼
 Core Audio Process Taps ── silencian la ruta original para no oírla doble
 (una compartida + una por cada app con volumen propio)
        │
        ▼
 Dispositivo agregado privado (tap + salida elegida)
        │  IOProc en tiempo real
        ▼
 Kernel DSP en C: preamp → EQ (hasta 16 biquads) → mejoras → audio espacial
                  → entorno acústico → auto-ganancia → limitador → volumen
        │                         │
        ▼                         ▼  ring buffers sin bloqueos
 Bocinas / audífonos       Analizador: FFT 8192 (vDSP) + medición BS.1770
                                  │
                                  ▼
                          Interfaz SwiftUI (~30 fps)
```

1. **Captura.** La app crea un *process tap* de Core Audio (macOS 14.2+) para las apps elegidas, o para todo el sistema excepto ella misma, más uno aparte por cada app con volumen propio. El kernel mezcla las capturas, cada una con su ganancia. El audio original queda silenciado mientras se captura.
2. **Ruteo.** Un dispositivo agregado privado une el tap con la salida elegida, para que entrada y salida compartan reloj.
3. **Procesamiento.** En cada bloque de audio, un kernel en C seguro para tiempo real (sin memoria dinámica ni bloqueos) aplica el preamp, la cascada de filtros biquad (RBJ, doble precisión), las mejoras, el audio espacial (sombra de cabeza de Brown–Duda, diferencia interaural de tiempo, señales de la pinna para la altura y reflexiones tempranas para la profundidad), el entorno acústico (reflexiones tempranas y reverberación tipo Freeverb), la ganancia automática, el limitador y el volumen. La interfaz publica los coeficientes nuevos mediante un *seqlock*, así que mover la curva nunca detiene el audio.
4. **Análisis.** El audio antes y después del EQ se copia a buffers circulares. Un hilo aparte calcula la FFT, la sonoridad con ponderación K, el true peak con sobremuestreo 4× y la ganancia necesaria para alcanzar el objetivo de nivel.
5. **Interfaz.** SwiftUI dibuja la curva, el espectro y los medidores; todo cambio se guarda automáticamente.

## Instalar

1. Descárgalo aquí: **[Ecualizador.dmg](https://github.com/GerardoHMX/ecualizador-mac/releases/latest/download/Ecualizador.dmg)** (siempre la versión más reciente).
2. Ábrelo y arrastra **Ecualizador** a **Aplicaciones**.
3. La primera vez macOS mostrará el aviso «No se ha abierto Ecualizador.app»: pulsa **Aceptar** (no «Trasladar a la Papelera»), ve a *Ajustes del Sistema › Privacidad y seguridad* y pulsa **Abrir de todos modos**.

   > **¿Por qué aparece?** macOS lo muestra con cualquier app que no esté registrada en el programa de pago de desarrolladores de Apple. Ecualizador es gratuita y por ahora no lo está, así que Apple no la ha revisado. Eso no significa que tenga algo malo: el código completo está en este repositorio, no instala controladores ni servicios y todo el audio se procesa en tu Mac. Sólo pide permiso para grabar el audio del sistema.
4. Cuando pida permiso para grabar el audio del sistema, pulsa **Permitir**.

Necesitas macOS 14.2 o posterior (Mac con chip Apple o Intel). Si rechazaste el permiso de audio, la app no intercepta nada (tu sonido sigue normal) y muestra un aviso con **Abrir Ajustes**; al activarlo y volver a la app, empieza a ecualizar sola. **Abrir ecualizador…** es la primera opción del ícono de la barra de menús (⌘O).

## Desinstalar

Desde la app, en cualquiera de estos lugares:

- Menú **Ecualizador › Desinstalar Ecualizador…** (junto a «Acerca de»).
- **Ajustes** (abajo del menú lateral) › **Desinstalar Ecualizador…**
- Ícono de la **barra de menús › Desinstalar Ecualizador…**

Al confirmar, la app detiene la captura (el audio vuelve a la normalidad), se mueve a la Papelera, borra tus ajustes y presets y retira el permiso de grabación de audio. Ecualizador no instala controladores ni servicios, así que no queda nada más en tu Mac.

**A mano:** sal de la app, arrastra *Ecualizador* de *Aplicaciones* a la Papelera y, si quieres borrar también los ajustes y el permiso, ejecuta en Terminal:

```sh
defaults delete app.ecualizador.mac
tccutil reset AudioCapture app.ecualizador.mac
```

## Requisitos

- macOS 14.2 o posterior (Apple Silicon o Intel).
- Command Line Tools de Xcode (Swift 5.9+). No hace falta Xcode completo.

## Compilar y abrir

```sh
./scripts/build_app.sh
open build/Ecualizador.app
```

La primera vez macOS pide permiso de **grabación de audio del sistema**. Si lo niegas, actívalo en *Ajustes del Sistema › Privacidad y seguridad › Grabación de pantalla y audio del sistema › Ecualizador* y pulsa **Reintentar** en la app. Como la firma es local (ad-hoc), macOS puede volver a pedirlo después de cada recompilación.

## Uso rápido

1. Reproduce algo en cualquier app y verifica que el estado diga **Procesando**.
2. En **Ecualizador**, elige un género o activa **Automático según la música**; también puedes arrastrar los puntos de la curva. Compara con **Bypass**.
3. Si quieres, enciende **Efectos de sonido** (elige un entorno), **Audio espacial** (mejor con audífonos) o **Mejoras de audio**.
4. Ajusta el **volumen general** en la barra superior; **Restablecer** devuelve todo a los valores de fábrica.
5. Si quieres que todo suene parejo, activa **Igualar sonoridad** (viene apagado) y elige un objetivo, por ejemplo −14 LUFS.
6. Para ecualizar sólo algunas apps, apaga **Todo el sistema** y activa las que quieras.
7. En **Automatización**, activa **Ajustes por salida** para que audífonos y bocinas tengan cada uno su sonido, y usa los atajos ⌃⌥⌘ sin abrir la ventana.

**Música del iPhone:** activa *Receptor AirPlay* en la Mac (*Ajustes › General › AirDrop y Handoff*) y envía el audio del iPhone a la Mac; el ecualizador lo procesa como cualquier otra app.

Si te quedas sin sonido, pulsa **Encendido** para apagar la captura o sal desde la barra de menús: al cerrar la app el audio vuelve a la normalidad.

## Publicar una versión

La app busca actualizaciones en el último release de GitHub (no cuenta los *pre-releases*). Para que la detecte y la instale:

1. Sube `CFBundleShortVersionString` en `Resources/Info.plist` (por ejemplo `1.3.0`).
2. Genera el instalador con `./scripts/package.sh`.
3. Crea el release con la etiqueta **`v` + la misma versión** (`v1.3.0`) y adjunta **`Ecualizador.dmg`**. Las notas del release se muestran en la app como «Novedades».

Si la etiqueta y la versión del `Info.plist` no coinciden, la app rechaza el instalador y ofrece descargarlo desde el navegador.

## Estructura del código

| Ruta | Contenido |
|---|---|
| `Sources/CEQSupport/` | Kernel DSP en C: EQ, mejoras, audio espacial, entorno acústico (reverberación), limitador, volumen, ring buffers y medidor BS.1770. |
| `Sources/Ecualizador/Audio/` | Process tap, dispositivo agregado, catálogo de apps y salidas, controlador del motor y detector automático del tipo de música. |
| `Sources/Ecualizador/DSP/` | Diseño de biquads y analizador (FFT, LUFS, auto-ganancia). |
| `Sources/Ecualizador/Model/` | Bandas, presets por género, efectos, objetivos de nivel, A/B y persistencia. |
| `Sources/Ecualizador/UI/` | Interfaz SwiftUI: gráfica, faders, los cuatro controles de sonido, panel de banda, tono, medidores, automatización, menú lateral por secciones y apariencia. |
| `Sources/Ecualizador/Automation/` | Atajos de teclado globales, aviso flotante (HUD) e inicio de sesión. |
| `scripts/build_app.sh` | Compila y empaqueta `build/Ecualizador.app`. |
| `scripts/package.sh` | Genera `build/Ecualizador.dmg` universal (Apple Silicon + Intel) para distribuir. |
| `docs/` | Sitio web (GitHub Pages: `index.html`, `styles.css`, `main.js`), imagen del proyecto y capturas de pantalla. |
