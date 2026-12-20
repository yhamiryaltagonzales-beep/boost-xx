BOOST XX – MAC PERFORMANCE OPTIMIZER   (macOS 11+, Intel y Apple Silicon; pensado para MacBook Pro 2017)
UNLOCK YOUR MAC. MAXIMIZE YOUR PERFORMANCE.

ESTADO REAL DE ESTA ENTREGA
- Código fuente completo en Swift/SwiftUI (APIs nativas, sin dependencias externas).
- NO está compilado: fue escrito en un entorno Linux sin Xcode/macOS, así que no pudo compilarse ni probarse allí.
  Es probable que al compilar por primera vez aparezcan algunos errores menores de Swift; hay que corregirlos.
- Los binarios (.app/.dmg) se generan con los pasos de abajo. La app resultante NO necesita Xcode, Python, Node ni Homebrew.

CÓMO OBTENER EL .DMG / .APP (elige una)
A) Sin instalar nada en tu Mac (recomendado): sube esta carpeta a un repositorio de GitHub.
   El workflow .github/workflows/build.yml compila en un Mac de GitHub y publica BOOST-XX.dmg
   (pestaña Actions -> Build BOOST XX -> Artifacts, o en Releases si creas una etiqueta v1.0.0).
   Después, en tu Mac:  bash install.command   (dentro del DMG montado)
   o un solo comando:   curl -fsSL https://raw.githubusercontent.com/TU_USUARIO/boost-xx/main/scripts/remote-install.sh | bash
   (cambia TU_USUARIO por tu usuario de GitHub).
B) En tu Mac con Command Line Tools (xcode-select --install, solo para compilar):
   bash scripts/build.sh      -> build/BOOST-XX.app y build/BOOST-XX.dmg
   bash install.command       -> instala en /Applications

INSTALAR
   Terminal:  bash install.command     (comprueba macOS, verifica archivos, copia a /Applications, quita la cuarentena, abre la app)

QUÉ HACE DE VERDAD
- Monitor: CPU, RAM y presión de memoria, GPU, temperaturas (SMC), RPM, lectura/escritura de disco, batería, procesos.
- Boost: baja a "prioridad de fondo" (política Darwin, reversible) los procesos secundarios que TÚ confirmas; nunca cierra apps.
  Bloquea la suspensión en perfil DJ. Registro de acciones y botón Revertir. Prueba antes/después con mediciones reales.
- DJ Mode: detecta Rekordbox, Serato, Traktor, VirtualDJ, djay, Mixxx, Resolume, Ableton; supervisa CPU/RAM; avisa de sobrecarga.
- Smart Analysis: solo lectura. Cuenta archivos, detecta posibles duplicados, mide la lectura del disco y supervisa CPU/RAM/disco mientras analiza tu programa DJ.
- Fan Control: lectura siempre. Escritura solo tras autorizar con contraseña de administrador (helper boostxx-helper).
  Respeta mínimo/máximo del fabricante, devuelve el control a macOS si la CPU pasa del límite o al cerrar la app.
- Smart Cleaner: cachés/registros/temporales -> Papelera, con confirmación. Excluye siempre archivos DJ, personales y del sistema.

LIMITACIONES (no se simulan)
- macOS gestiona la RAM por sí mismo: no hay "limpiador de RAM" ni se promete uno.
- Subir la prioridad de otros procesos requiere root; BOOST XX hace lo contrario (baja a los demás), que sí es posible sin root.
- No se puede acelerar el análisis interno de Rekordbox/Serato ni tocar sus bases de datos; solo se mide y diagnostica.
- No se fuerzan frecuencias de CPU ni se desactiva SIP ni protecciones térmicas.
- Firma "ad-hoc": no está notarizada. install.command quita la cuarentena; si abres el DMG a mano, usa clic derecho -> Abrir.
- El SMC cambia entre modelos/macOS; si una clave no existe se muestra "N/D".
- Probar en tu Mac: ejecuta  /Applications/BOOST-XX.app/Contents/MacOS/boostxx-helper status
