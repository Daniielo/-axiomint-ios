# AxiomINT para iPhone · primer candidato privado

Proyecto nativo SwiftUI para iPhone (iOS 17 o posterior). No usa un WebView ni requiere cambiar la PWA o el servidor. Inicia sesión Owner por el hostname privado de Tailscale y consulta el estado operativo, la próxima apertura guardada y los saldos y posiciones de Alpaca Live y Paper en vistas separadas, incluidas pérdidas y ganancias no realizadas. Distingue la vigencia y el poder de compra del efectivo. No incorpora credenciales de Alpaca ni envía órdenes directamente al bróker.

La contraseña solo se envía al servidor HTTPS introducido y la sesión queda en memoria. No se siguen redirecciones HTTP ni se guarda la respuesta financiera en caché de disco. El selector de apps no muestra la pantalla privada. Si se pierde la sesión, se ocultan los datos. El servidor conserva las comprobaciones Tailscale, Owner y mismo origen.

**Explorar AxiomINT** reúne Assistant, Radar, seguimiento, Learning, Strategy Lab, Shadow, Replay, diarios, avisos, preparación, recursos y Centro de Desarrollo. La pestaña Aprobaciones muestra la prueba Live y permite aprobar o revocar individualmente con los controles existentes de Mobile. No envía órdenes al bróker desde el teléfono, no implementa ventas y no incluye notificaciones push nativas. Assistant usa el historial Owner del mismo canal Mobile, incluido el borrado confirmado de ese historial.

Assistant ofrece preguntas iniciales editables, indica cuándo espera una respuesta y conserva la conversación si falla una recarga. Un reintento de la misma pregunta conserva la clave de idempotencia cuando no se confirmó el envío. Aprobaciones muestra la última observación, la P/G bruta y los motivos de revisión que reporta el servidor. El seguimiento no vende: no hay autorización anticipada ni un objetivo de ganancias activo.

**Sugerir símbolo** prepara una pregunta editable para investigar un activo; no envía el mensaje ni crea una propuesta de compra. La compra experimental sigue en Aprobaciones. Las ventas Live todavía no tienen un flujo de órdenes en este cliente. Para avisos con el teléfono bloqueado, el candidato separado de [Web Push de Mobile](../AXIOM_MOBILE_PUSH.md) usa la web instalada desde Safari, no el IPA de AltStore.

## Prueba en un iPhone propio

1. En un Mac con Xcode, abre [AxiomINT.xcodeproj](AxiomINT.xcodeproj). En Signing & Capabilities elige tu equipo de firma personal. Si el identificador de la app ya se utiliza en otro equipo, cámbialo.
2. Conecta el iPhone, selecciona el dispositivo como destino y ejecuta desde Xcode. Habilita Developer Mode cuando Apple lo solicite. Esto es una instalación de desarrollo, no una publicación.
3. Comprueba primero con una instalación aislada del servicio Mobile. Introduce solo el nombre privado de Tailscale, sin ruta ni esquema, y usa la contraseña Owner del entorno de prueba. Prueba inicio, refresco, retorno al primer plano, pérdida de conexión y cierre de sesión.
4. No inicies sesión con la app nativa en producción mientras estés aprobando una orden en Mobile: la app comparte el canal `mobile` y un inicio nuevo puede invalidar la sesión web anterior. No se probó acceso contra producción.

Contabo no dispone de Xcode ni del SDK iOS. El propietario ya probó instalar una actualización de una versión anterior con AltStore Classic; todavía hay que comprobar esta versión en un iPhone físico. El contrato de sesión y la ruta de finanzas se verificaron en la suite de backend con datos de prueba.

## Compilar sin un Mac propio

El workflow manual de [compilación iOS](../.github/workflows/ios-build.yml) usa un runner macOS y solo descarga el árbol `ios/` al espacio de trabajo del job. Ejecuta el mismo [script de compilación](build.sh), sin firma y sin acceso a Contabo ni a una cuenta de Alpaca. El modo predeterminado compila para simulador sin subir artefactos. Con la casilla **Build an unsigned IPA for a physical iPhone**, compila para dispositivo y guarda el IPA sin firma, como artefacto del repositorio privado. No subas credenciales ni material de firma al workflow. **El IPA sin firma no se instala directamente en iPhone.**

El remoto de distribución es privado y contiene solamente la app y el workflow. No incluyas bases, credenciales, hostnames privados ni el historial del backend. Verifica la cuota incluida antes de lanzar el job. La firma para instalar en el iPhone se hace aparte.

Si no tienes Mac propio, puedes firmar el IPA localmente desde Windows mediante [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows). Es una herramienta de terceros que pide autenticación con tu cuenta Apple en tu PC; no ingreses esa cuenta en GitHub. La firma personal gratuita caduca y necesita renovación periódica. No desactives protecciones del sistema para instalarla.

## Actualizaciones sin descargar ZIP

Para publicar una actualización, el mantenedor comprueba que la compilación cabe en la cuota incluida de Actions y envía una etiqueta nueva `ios-update-*` apuntando al commit actual de `main` en el repositorio privado de la app. Los commits normales no disparan compilaciones. **AxiomINT iPhone build** conserva la opción manual de iPhone físico como respaldo.

Al terminar, GitHub guarda el IPA y la huella en la rama privada `ios-delivery`. No es necesario descargar ni adjuntar el artefacto ZIP. El mantenedor importa el binario con el acceso Git ya configurado en Contabo:

```bash
python3 -B ios/distribution/import_delivery.py /ruta/repo-privado /ruta/catalogo 'https://equipo.tailnet.ts.net:8443'
```

La importación exige que el build corresponda al commit actual de `main` y comprueba la huella, el identificador y el número de compilación del IPA. Conserva las versiones previas y reemplaza el catálogo al final. El listener está separado de la web existente y se expone **solo al tailnet con acceso limitado al Owner**, nunca por Funnel ni en un repositorio público. El build 9.1 se importó directamente desde el repositorio privado a Contabo; queda pendiente probar el disparador por etiqueta en una próxima entrega.

En el iPhone, agrega el enlace terminado en `/source.json` una sola vez en **AltStore → Browse → Sources**. Después de que Contabo importe cada compilación, basta con actualizar AxiomINT en AltStore. La firma/renovación sigue dependiendo de AltServer.
