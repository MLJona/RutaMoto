# RutaMoto

App de iPhone que muestra tu ruta en el tablero de una CFMOTO con MotoPlay: mapa, próximo giro, hora de llegada y kilómetros que faltan. Buscas el destino en el teléfono, pulsas **Ir** y **Conectar al tablero**.

<p>
<img src="imagenes/tablero-ruta.jpg" width="60%" alt="RutaMoto en el tablero de una CFMOTO 675: próxima vuelta, hora de llegada y mapa">
<img src="imagenes/telefono.jpg" width="24%" alt="RutaMoto en el iPhone, con el mapa difuminado">
</p>

> **Estado: primeras pruebas (diciembre de 2026).** Ya se conectó a una CFMOTO 675 real con un iPhone 17, con la moto parada. Falta probarla rodando, con sol, y medir cuánto se calienta el teléfono. Las calles y el Wi-Fi de las fotos están difuminados a propósito.

RutaMoto adapta [OpenCfMoto para iOS](https://github.com/Kevinparra535/opencfmoto-ios), de Kevinparra535, que a su vez viene de [OpenCfMoto para Android](https://github.com/zanderp/open-cfmoto), de zanderp. Ellos hicieron la parte difícil: la conexión con la moto. Lo propio de RutaMoto es el diseño del tablero y las pantallas en español. Se hizo con ayuda de Claude.

## Ayúdanos a probar

Pruébala primero **con la moto parada** y cuéntalo en [Issues](https://github.com/IDGS-903-21000468/RutaMoto/issues):

- Qué moto, qué iPhone y qué versión de iOS tienes.
- Si conectó y si el mapa se ve completo.
- Después de unos 20 minutos, si el iPhone se calienta más, igual o menos que con la app oficial.

Antes de publicar capturas o el registro, tapa tus calles y el nombre y la clave del Wi-Fi de tu moto.

**Idea a futuro, todavía sin hacer:** transmitir la pantalla del iPhone para ver Google Maps o Waze en el tablero.

## Antes de nada: comprueba tu moto

El tablero debe mostrar un **código QR** en MotoPlay o Conexión telefónica. Si esa opción no aparece, pregunta en el concesionario: sin el QR, esta app no puede conectarse.

Para saber hoy mismo si tu moto es compatible, prueba la [beta en TestFlight](https://testflight.apple.com/join/aWur6hxp) de OpenCfMoto, el proyecto en el que se basa RutaMoto. Usa el mismo protocolo y no necesita Mac.

## Instalarla en tu iPhone

Necesitas una Mac; todavía no hay descarga directa ni TestFlight.

1. Instala **Xcode** desde la App Store del Mac y ábrelo una vez para que termine de configurarse. Debe ser compatible con la versión de iOS de tu iPhone.
2. En Xcode ▸ Settings ▸ Accounts, añade tu Apple ID.
3. Pon tu Team ID en `Config/Local.xcconfig` (si no existe, copia `Local.xcconfig.example`). `PREFIJO_ID` debe ser un identificador solo tuyo.
4. Abre `RutaMoto.xcodeproj`, conecta el iPhone y elígelo como destino.
5. En el iPhone, activa Ajustes ▸ Privacidad y seguridad ▸ **Modo de desarrollador**.
6. Pulsa **Run**. Si iOS dice que el desarrollador no es de confianza, autorízalo en Ajustes ▸ General ▸ VPN y gestión de dispositivos.

| | Cuenta gratuita (`VARIANTE = free`) | Cuenta de pago, 99 USD/año (`VARIANTE = full`) |
|---|---|---|
| Duración | 7 días; luego pulsa Run otra vez | Hasta un año |
| Wi-Fi de la moto | Te unes tú desde Ajustes; la app muestra la clave | La app se une sola |

Si cambias `project.yml` o añades archivos, ejecuta `xcodegen generate`.

## Primera prueba en la moto (parado)

1. Cierra la app oficial de CFMOTO: usa los mismos puertos.
2. Abre MotoPlay en el tablero y deja el QR a la vista.
3. En RutaMoto pulsa **Vincular mi moto** y escanéalo.
4. Acepta los permisos de ubicación, cámara y red local.
5. Con la cuenta gratuita, únete a la red que indica la app y vuelve a ella.
6. Cuando diga **En el tablero**, busca un destino y pulsa **Ir**.

Si falla: Moto y ajustes ▸ **Preparar registro**. Ahí queda anotado en qué paso se detuvo.

## Límites

- **No es CarPlay** ni muestra Google Maps o Waze. CarPlay exige hardware certificado por Apple; RutaMoto dibuja su propio mapa.
- **No bloquees el iPhone** durante la ruta: iOS detiene el vídeo y el mapa se pausa. Usa **Modo bolsillo**, que deja la pantalla en negro, y lleva el teléfono cargando.
- **Usa tus datos móviles**: el Wi-Fi de la moto no tiene internet.
- El mapa del tablero sale de OpenFreeMap; las búsquedas y rutas, de servicios públicos de OpenStreetMap. Son gratuitos y pueden fallar o saturarse. Reciben tus búsquedas y posiciones.
- Elige la ruta antes de arrancar.
- Con los **botones del manillar** activados, la moto muestra un cartel de música («OpenCfMoto < > mover») que puede tapar el nombre de la calle. Al presionar un botón, los controles aparecen unos 8 segundos.

## ¿Y Android?

Usa [zanderp/open-cfmoto](https://github.com/zanderp/open-cfmoto/releases): es gratis, está más probado y ya lleva **Android Auto** (Google Maps, Waze, Spotify) al tablero.

## Por qué Swift y no .NET MAUI

Lo difícil aquí es codificar vídeo H.264, mantener los sockets en el Wi-Fi de la moto mientras internet va por datos móviles, y los permisos de iOS. Con MAUI habría que escribir esa parte para cada sistema igualmente. En Swift ya existe, con pruebas, y en Android ya hay una app mejor.

## Probar sin moto

Necesita Python 3 y, para ver las imágenes, `ffmpeg`. No necesita Xcode:

```bash
Pruebas/probar.sh
```

Compila las pantallas para macOS, busca un destino, calcula la ruta y la envía a un tablero simulado de 675 SR-R, con una reconexión. Las capturas y el vídeo recibido quedan en `Pruebas/salida/`. El Wi-Fi, el GPS y la voz son simulados. El mapa del teléfono sale con colores raros y sin marcadores porque la captura se hace con la ventana oculta.

## Estructura

- `App/Pantallas`: la interfaz de RutaMoto.
- `App/Servicios`: arranque y adaptadores de iOS.
- `Packages/OpenCfMotoKit`: protocolo, navegación y vídeo (de OpenCfMoto, con unos pocos enganches para el tablero propio; ver `NOTICE`).
- `App/Tablero`: mapa y diseño del tablero. `PruebaMac <carpeta> diseno` dibuja los casos raros y mide el tiempo por imagen.
- `Herramientas/fakedash`: el tablero simulado.

## Licencia

AGPL-3.0-or-later, como el proyecto original. Puedes usarla y modificarla; si la distribuyes, debes publicar el código. Publicarla en la App Store necesitaría permiso de los autores originales. Ver `NOTICE` y `CREDITS.md`.

Sin afiliación con CFMOTO, Carbit ni Apple.
