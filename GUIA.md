```bash
make test
```

**Regla de oro.** Una coincidencia indica dónde está la ruta. Para leer, modificar o ejecutar el archivo, cada aplicación debe verificar sus propios permisos. Un resultado vacío con cobertura parcial no demuestra que el archivo no exista.

## Primera ejecución

Desde la raíz del repositorio, sigue los [pasos de instalación](README.md#instalacion). Si ya compilaste, ejecuta `zig-out/bin/zifind --index` una vez y sustituye `zifind` por esa ruta en los ejemplos si aún no lo tienes en el PATH. Las pruebas usan directorios temporales. El comando de indexación real recorre todo HOME, también los ocultos.

Las transcripciones de la guía usan rutas, nombres de cuenta e identificadores normalizados. Las cantidades y las rutas variarán en cada equipo.

## Activar una sesión de búsqueda

Ejecuta `zifind on` y elige un entero positivo seguido de `s` (segundos), `m` (minutos), `h` (horas) o `d` (días). No hay un valor predeterminado. Introduce tu contraseña únicamente en el aviso de sudo de tu terminal.

```console
$ zifind on
¿Cuánto tiempo? Usa s, m, h o d (ej. 45m, 3h, 2d)
```

También puedes dar la duración directamente. El siguiente ejemplo llegó al aviso real de autenticación. Se canceló sin introducir una contraseña.

```console
$ zifind 3h on
Primera activación: sudo aplicará chattr +a a ~/.zifind/searches.jsonl. Se guardarán las consultas.
[sudo] password for usuario:
```

Una vez autenticado, el plazo es común a las terminales de tu cuenta para ese HOME. Usar ZiFind no lo renueva. La suspensión cuenta y reiniciar invalida la sesión. Para elegir otro plazo, vuelve a autenticarte. Si quieres buscar un archivo cuyo nombre coincide con una orden, usa `--exact` antes del nombre.

Consulta cuánto queda sin revelar rutas.

```console
$ zifind --session
ZiFind bloqueado.
```

Para cerrar antes de tiempo, ejecuta cualquiera de estas órdenes.

```console
$ zifind off
ZiFind bloqueado.
```

```console
$ zifind --lock
ZiFind bloqueado.
```

Al bloquear, la TUI se cierra y se deniegan las consultas y el informe de rutas de `--status`. El indexador continúa. No se cierran ventanas de Archivos que ya se abrieron ni se borra la salida previa de la terminal.

**Límite de seguridad.** Este bloqueo protege la interfaz local. ZiFind solicita la validación de [sudo](https://manpages.ubuntu.com/manpages/noble/man8/sudo.8.html) sin elevar el buscador ni Nautilus. No guarda la contraseña. Guarda el vencimiento y el identificador de arranque en `~/.zifind/access`. Otro proceso bajo la misma cuenta puede alterar ese estado o consultar directamente SQLite. Las versiones antiguas tampoco aplican el bloqueo. Bloquea tu sesión de escritorio cuando dejes la máquina.

Los ejemplos de búsqueda que siguen requieren una sesión activa. En una instalación nueva, crea antes el índice con `--index` o `--watch`. La prueba automática usa directorios temporales y simula sesiones ya autorizadas. **NO PROBADO** el ingreso de una contraseña real y el posterior desbloqueo completo.

## Historial obligatorio

La primera activación prepara `~/.zifind/searches.jsonl` con permisos 0600. Solo para proteger ese archivo vacío, sudo ejecuta `chattr +a`. ZiFind verifica el atributo en el descriptor abierto antes de habilitar la sesión y antes de cada consulta. En las activaciones posteriores solo solicita validación. La búsqueda y la TUI conservan tus permisos normales.

Con una sesión abierta consulta el historial desde la terminal. En la prueba con el ejecutable de producción bloqueado respondió así.

```console
$ zifind --history
ZiFind bloqueado. Ejecuta zifind on en tu terminal.
error: Locked
```

Esta línea procede de una prueba aislada con la protección de solo anexado simulada.

```json
{"utc":"2026-12-30T06:33:46.968Z","uid":1000,"source":"cli","mode":"contains","query":"naranja","kind":"file","extensions":["mp4","mkv"]}
```

Cada línea guarda la hora UTC, el identificador local de usuario, el origen, el modo de búsqueda, el texto y los filtros. La TUI registra cada consulta que ejecuta al hacer una pausa al escribir, aunque no encuentre nada o canceles después. Las flechas no generan búsquedas. La línea se sincroniza antes de consultar SQLite, así que también puede haber solicitudes que se interrumpieron después del registro. No se copian resultados ni contraseñas. El texto buscado se guarda literalmente. Evita pegar secretos.

ZiFind no tiene opción para borrar, rotar ni desactivar el historial. Volver a indexar conserva sus entradas. Si no puede escribir y sincronizar la línea, no entrega resultados. El archivo crece mientras lo usas. Vigila el espacio disponible.

El [atributo de Linux de solo anexado](https://man7.org/linux/man-pages/man2/FS_IOC_GETFLAGS.2const.html) impide a usuarios sin privilegios borrar o truncar ese archivo. Un administrador con la capacidad necesaria puede retirar el atributo. Otro programa de tu cuenta puede leer o añadir líneas, y versiones antiguas pueden consultar el índice sin este registro. El historial cubre las búsquedas de esta versión, sin garantizar el origen de cada línea.

**NO PROBADO** el alta final con contraseña y el rechazo real del borrado por el kernel en este equipo. Las pruebas con el binario instalado verifican que se bloquea una búsqueda sin el atributo. Los casos positivos usan un ejecutable de pruebas separado y directorios temporales.

## Elegir con las flechas y mostrar en GNOME

```bash
zifind -i naranja-en-la-niebla-4050
```

La lista se abre en la terminal. Así se vio el 30 de diciembre de 2026, sin los colores.

```text
 ZiFind   parcial · vigilancia parcial
 Buscar   naranja-en-la-niebla-4050▏

 › naranja-en-la-niebla-4050.mp4
   ~/Vídeos

 1/1
 ↑↓ Mover   Enter Mostrar en Archivos   Esc Salir   Ctrl+U Limpiar
```

Con `zifind -i` puedes empezar a escribir directamente. `--tui` y `--interactive` son equivalentes a `-i`. El nombre exacto aparece primero, seguido de las coincidencias parciales. Añade `--exact` antes del nombre para excluir los fragmentos. El filtro `--type file` va después del texto.

| Tecla | Acción |
|---|---|
| ↑ y ↓ | Mover la selección entre resultados. Debajo de cada nombre aparece su carpeta. |
| Enter | Mostrar el elemento seleccionado en su carpeta en Archivos de GNOME. También funciona con carpetas. El archivo no se ejecuta. |
| Re Pág y Av Pág | Cambiar de página. |
| Inicio y Fin | Ir al primer o al último resultado mostrado. |
| Retroceso y Ctrl+U | Borrar el último carácter o limpiar el texto completo. |
| Esc y Ctrl+C | Salir sin abrir Archivos. |

Mientras aparece «Buscando…», Enter termina la búsqueda. Espera a ver una fila resaltada para elegirla. Si aparecen 500+ resultados, escribe más letras para reducir la lista. Las consultas normales sin `-i` siguen devolviendo todas las rutas.

Para usar la lista se necesita una terminal de al menos 30 columnas por 8 filas. Para mostrar el elemento necesitas Nautilus en la sesión gráfica. Si la ruta cambió después de cargar la lista, `SelectionChanged` cancela la acción. Vuelve a buscar para actualizar los resultados.

## Filtrar por extensión

```bash
zifind -i naranja -mp4
```

En la prueba con HOME, el encabezado y la primera fila se vieron así.

```text
 ZiFind   parcial · vigilancia parcial
 Buscar   naranja▏
 Formato  .mp4
 › naranja-en-la-niebla-4050.mp4
   ~/Vídeos
```

Usa un solo guion por formato. Puedes sustituir `-mp4` por cualquier extensión, incluidas `-md`, `-tar.gz` y las de tus propios proyectos. Si pones varias, basta con que coincida una. El filtro distingue el final del nombre, por lo que `-mp4` incluye `.MP4` y descarta `.mp4.bak`. Ignora mayúsculas ASCII en la extensión. No inspecciona los bytes del archivo.

Puedes empezar solo con el formato, por ejemplo `zifind -i -pdf`, y escribir después. Ctrl+U borra el texto y conserva los filtros. Para buscar en todos los formatos, omite los filtros al iniciar. Un nombre literal que empiece por guion se puede buscar con `--exact`.

La extensión se aplica antes del límite de 500 filas y selecciona archivos regulares salvo que especifiques otro tipo con `--type`. En la CLI, añadir una extensión permite buscar un fragmento. Usa `--exact` para mantener la coincidencia exacta. Así se contaron las rutas para dos formatos, omitiendo el aviso de cobertura en esta transcripción.

```console
$ zifind naranja -mp4 -mkv | wc -l
8
```

## Buscar sin recordar la carpeta

Esta consulta devolvió la siguiente salida en Ubuntu el 29 de diciembre de 2026.

```bash
zifind naranja-en-la-niebla-4050.mp4
```

```text
parcial | vigilancia parcial | último escaneo Unix 1798609588 | privado ~/.zifind fuera del índice
$HOME/Vídeos/naranja-en-la-niebla-4050.mp4
```

Si recuerdas un fragmento, usa el modo parcial. Para ver solo archivos regulares añade el filtro. Las columnas de detalle son tipo, bytes, dispositivo e inode y ruta.

```console
$ zifind --contains naranja-en-la-niebla-4050 --type file --details
parcial | vigilancia parcial | último escaneo Unix 1798609588 | privado ~/.zifind fuera del índice
file    1194604    1:12345    $HOME/Vídeos/naranja-en-la-niebla-4050.mp4
```

Ambos modos distinguen mayúsculas y acentos. El fragmento es literal, sin comodines. Los filtros disponibles son `file`, `dir`, `link` y `other`. La búsqueda se limita a nombres. Ninguna consulta lee el contenido.

## Crear y actualizar el índice

En un equipo nuevo compila desde la raíz del repositorio con Zig 0.16.0, GNU Make, pkg-config, libc, los encabezados Linux, SQLite de desarrollo y ncursesw 6 de desarrollo. Las pruebas requieren Python 3. Esta compilación deja el ejecutable en `zig-out/bin/zifind`.

```console
$ make test
mkdir -p "zig-out/bin"
zig build-exe main.zig -lc -lsqlite3 /usr/lib/x86_64-linux-gnu/libncursesw.so.6 -ltinfo -O ReleaseSafe -fno-llvm -femit-bin="zig-out/bin/zifind"
zig fmt --check main.zig scan.zig database.zig tui.zig access.zig audit.zig test_audit.zig
zig test access.zig -lc -O ReleaseSafe -fno-llvm
1/2 access.test.explicit positive durations and overflow...OK
2/2 access.test.round trip private state, no refresh and immediate lock...OK
All 2 tests passed.
zig build-exe test_audit.zig -lc -lsqlite3 /usr/lib/x86_64-linux-gnu/libncursesw.so.6 -ltinfo -O ReleaseSafe -fno-llvm -femit-bin=zig-out/test-audit
python3 -u test.py zig-out/test-audit
ok: snapshot, hidden, duplicates, hard links, symlinks, FIFO, denied, exclusions, stale
ok: live create, rename, write, delete, single writer
ok: kernel IN_Q_OVERFLOW, recovered missing event, no ghost paths
ok: periodic reconciliation
ok: offline state
ok: locked reads, background indexing, fixed deadline, lock, reboot
ok: snapshot copied from a different HOME
python3 -u test_tui.py zig-out/test-audit
ok: arrows, duplicate names, exact first, accents, literal argv, Enter selects only
ok: exact filter, limit, cancel, empty, stale selection, terminal restored
ok: extensions before cap, 1200 decoys, custom, compound, multiple, single dash, live filter
ok: duration prompt, idle expiry and cross-terminal revocation without launching GNOME
ok: TUI logs executed edits once, navigation adds no events
python3 -u test_audit.py "zig-out/bin/zifind" zig-out/test-audit
ok: production denies unaudited query and history without append-only flag
ok: UTC, literal names, filters, no hits, preserved history after rebuild
ok: failed append blocks results and preserves prior records
ok: fail closed on unsafe permissions and hard links
```

Los siguientes ejemplos se ejecutaron con un HOME de prueba que contiene dos carpetas y dos archivos llamados `ejemplo`. En tu sesión, sin cambiar HOME, ZiFind recorre toda la carpeta personal, incluidos los proyectos y los ocultos.

Para generar una instantánea y terminar, cuando el servicio esté detenido, ejecuta lo siguiente.

```console
$ zifind --index
indexado 4 entradas, 0 omisiones
```

Puedes excluir directorios de forma explícita. La opción se puede repetir y compara el nombre exacto de la carpeta a cualquier profundidad. Solo se aplica a ese escaneo o sesión del servicio.

```console
$ zifind --index --exclude .git
indexado 2 entradas, 1 omisiones
```

Para revisar la cobertura usa el estado. La lista de rutas va a la salida estándar y el resumen a la salida de error.

```console
$ zifind --status
parcial | instantánea | último escaneo Unix 1798610179 | privado ~/.zifind fuera del índice
entradas 2 | eventos perdidos (lotes) 0 | directorios sin watch 2
excluded    $HOME/.git
```

Para mantener el índice en vivo, ejecuta el servicio una sola vez y busca desde otra terminal. Puedes detener el proceso en primer plano con Ctrl+C. El intervalo se mide en segundos desde el final del escaneo. Si omites el intervalo se usa una hora.

```console
$ zifind --watch --interval 21600
indexado 4 entradas, 0 omisiones
```

El ejemplo fija el intervalo en seis horas. El programa no configura el inicio automático. El índice permanece en disco y puedes volver a ejecutar el comando para reanudar la vigilancia.

Para pasar rutas a otra herramienta, `--null` conserva incluso saltos de línea dentro de nombres. Aquí se convierten los separadores a saltos de línea solo para ilustrar la salida. Usa `--exact` también para nombres que empiecen con dos guiones.

```console
$ zifind --exact ejemplo --null | tr '\0' '\n'
sin omisiones registradas | instantánea | último escaneo Unix 1798610179 | privado ~/.zifind fuera del índice
$HOME/Vídeos/ejemplo
$HOME/.git/ejemplo
```

## Interpretar los avisos

| Aviso | Significado y acción |
|---|---|
| AuditProtectionLost / AuditUnsupported | Falta la protección o el sistema de archivos no la admite. Si el archivo ya tiene datos, pide a un administrador revisar el historial existente. |
| AuditUnavailable / UnsafeAuditFile | Verifica que el historial sea un archivo privado regular de tu cuenta, sin enlaces. |
| AuditBusy / AuditWrite / AuditSync | No se registró la búsqueda de forma segura. Revisa el espacio o reintenta si estaba ocupado. |
| Locked / SessionExpired | Activa otra sesión con el plazo que quieras. |
| InvalidDuration | Usa un número entero positivo y una unidad. El valor tiene que caber en el reloj del sistema. |
| AuthenticationFailed | La validación de sudo falló o fue cancelada. No se abrió una sesión nueva. |
| pendiente | Reconciliación en curso o interrumpida. Puedes ver el último índice confirmado. Unix 0 indica que todavía no hay un escaneo terminado. |
| parcial | Hay omisiones. Revisa las rutas en el estado. |
| open, fdopendir, readdir, stat, cycle | No se pudo abrir, listar o consultar esa ruta, o se detectó un ciclo. Verifica disponibilidad y permisos. |
| excluded | Se omitió la carpeta por una opción explícita. |
| vigilancia parcial | Algunas carpetas indexadas dependen del reescaneo periódico. Los archivos nuevos pueden tardar en aparecer. |
| instantánea | No hay un escritor activo. Vuelve a escanear o inicia el servicio para captar novedades. |
| eventos perdidos | Se detectó pérdida o ambigüedad de eventos y se inició una reconstrucción. El contador registra lotes. |
| AlreadyIndexing | Ya hay un escritor. Puedes seguir consultando. |
| LowDiskSpace | Se detectaron menos de 2 GiB disponibles durante el escaneo. Comprueba el espacio antes de reintentar. |
| UnsafeStorage | Revisa que ~/.zifind sea un directorio privado propio, sin acceso para otros usuarios. |

## Trampas

- El primer recorrido puede tardar minutos. Un reinicio del servicio empieza con otro recorrido completo. El registro WAL de SQLite puede ocupar temporalmente tanto como la base. Reserva espacio para ambos y para la ordenación.
- El límite interno de 131 072 vigilancias deja margen a otras aplicaciones. Se reserva una parte para carpetas de primer nivel. No se modifican los límites de Linux.
- No se siguen enlaces simbólicos. Se indexa el enlace en sí. La carpeta privada de ZiFind queda fuera para evitar que cada escritura reactive el servicio.
- El índice contiene nombres sensibles. Mantenlo privado. Las rutas se comprueban antes de imprimirlas, pero aún pueden cambiar después. Dispositivo e inode no son identificadores eternos.
- La salida normal escapa caracteres de control y barras inversas. No mezcles `--null` con `--details`. Una consulta válida sin coincidencias también termina con código cero.
