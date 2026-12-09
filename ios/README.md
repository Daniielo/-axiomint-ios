# AxiomINT para iPhone · primer candidato privado

Proyecto nativo SwiftUI para iPhone (iOS 17 o posterior). No usa un WebView ni requiere cambiar la PWA o el servidor. Inicia sesión Owner por el hostname privado de Tailscale y consulta el estado operativo, la próxima apertura guardada y los saldos y posiciones de Alpaca Live y Paper en vistas separadas, incluidas pérdidas y ganancias no realizadas. Distingue la vigencia y el poder de compra del efectivo. No incorpora órdenes, aprobaciones ni credenciales de Alpaca.

La contraseña solo se envía al servidor HTTPS introducido y la sesión queda en memoria. No se siguen redirecciones HTTP ni se guarda la respuesta financiera en caché de disco. El selector de apps no muestra la pantalla privada. Si se pierde la sesión, se ocultan los datos. El servidor conserva las comprobaciones Tailscale, Owner y mismo origen.

## Prueba en un iPhone propio

1. En un Mac con Xcode, abre [AxiomINT.xcodeproj](AxiomINT.xcodeproj). En Signing & Capabilities elige tu equipo de firma personal. Si el identificador de la app ya se utiliza en otro equipo, cámbialo.
2. Conecta el iPhone, selecciona el dispositivo como destino y ejecuta desde Xcode. Habilita Developer Mode cuando Apple lo solicite. Esto es una instalación de desarrollo, no una publicación.
3. Comprueba primero con una instalación aislada del servicio Mobile. Introduce solo el nombre privado de Tailscale, sin ruta ni esquema, y usa la contraseña Owner del entorno de prueba. Prueba inicio, refresco, retorno al primer plano, pérdida de conexión y cierre de sesión.
4. No inicies sesión con la app nativa en producción mientras estés aprobando una orden en Mobile: la app comparte el canal `mobile` y un inicio nuevo puede invalidar la sesión web anterior. No se probó acceso contra producción.

Contabo no dispone de Xcode ni del SDK iOS. Compilación, firma y comprobación física están pendientes. El contrato de sesión y la ruta de finanzas se verificaron en la suite de backend con datos de prueba.

## Compilar sin un Mac propio

El workflow manual de [compilación iOS](../.github/workflows/ios-build.yml) usa un runner macOS y solo descarga el árbol `ios/` al espacio de trabajo del job. Ejecuta el mismo [script de compilación](build.sh), sin firma y sin acceso a Contabo ni a una cuenta de Alpaca. El modo predeterminado compila para simulador sin subir artefactos. Con la casilla **Build an unsigned IPA for a physical iPhone**, compila para dispositivo y guarda el IPA sin firma, como artefacto del repositorio privado. No subas credenciales ni material de firma al workflow. **El IPA sin firma no se instala directamente en iPhone.**

No se configuró ningún remoto. Para ejecutarlo sin transferir el repositorio completo, usa un repositorio privado que contenga solamente `ios/` y ese workflow, en su rama predeterminada. No incluyas bases, credenciales, hostnames privados ni el historial del backend. Verifica la cuota incluida antes de lanzar el job. La firma para instalar en el iPhone se hace aparte.

Si no tienes Mac propio, puedes firmar el IPA localmente desde Windows mediante [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows). Es una herramienta de terceros que pide autenticación con tu cuenta Apple en tu PC; no ingreses esa cuenta en GitHub. La firma personal gratuita caduca y necesita renovación periódica. No desactives protecciones del sistema para instalarla.
