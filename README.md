<a id="zifind"></a>

<div align="center">
  <img src="docs/assets/hero.png" width="100%" alt="ZiFind encuentra tres videos y resalta naranja-en-la-niebla.mp4 en Vídeos">
  <h1>ZiFind</h1>
  <p><strong>Busca archivos en todo tu HOME y salta a su carpeta desde la terminal.</strong></p>
  <p><sub>Linux · Zig 0.16.0 · SQLite · Interfaz de terminal con ncursesw</sub></p>
  <p>
    <a href="https://github.com/DannyBaanks/ZiFind/actions/workflows/test.yml"><img alt="Pruebas en Linux" src="https://img.shields.io/github/actions/workflow/status/DannyBaanks/ZiFind/test.yml?branch=main&amp;label=pruebas&amp;style=flat-square"></a>
    <a href="LICENSE"><img alt="Licencia GPLv3 o posterior" src="https://img.shields.io/badge/Licencia-GPLv3%2B-3568B8?style=flat-square"></a>
    <img alt="Zig 0.16.0" src="https://img.shields.io/badge/Zig-0.16.0-F7A41D?style=flat-square">
    <img alt="Linux x86_64" src="https://img.shields.io/badge/Linux-x86__64-132532?style=flat-square">
    <img alt="Índice local" src="https://img.shields.io/badge/%C3%ADndice-local-42C6CE?style=flat-square">
  </p>
  <p><a href="#galeria">Galería</a> &middot; <a href="#instalacion">Instalación</a> &middot; <a href="#consultas">Consultas</a> &middot; <a href="#arquitectura">Arquitectura</a> &middot; <a href="#pruebas">Pruebas</a> &middot; <a href="GUIA.md">Guía completa</a></p>
</div>

¿Guardaste el video en Descargas, en Vídeos o en alguna carpeta de un proyecto? Con el índice preparado y una sesión activa, basta con recordar una palabra.

```bash
zifind -i naranja -mp4
```

Usa <kbd>↑</kbd> y <kbd>↓</kbd> para elegir entre rutas. Pulsa <kbd>Enter</kbd> para que Archivos de GNOME abra la carpeta con el video seleccionado, sin reproducirlo.

<table>
<tr>
<td width="33.3%" valign="top"><strong>01 · Todo HOME</strong><br><br>Incluye carpetas ocultas y proyectos. Las rutas que no se pudieron recorrer aparecen en el informe de cobertura.</td>
<td width="33.3%" valign="top"><strong>02 · Filtra por formato</strong><br><br>Combina extensiones como <code>-pdf -svg</code> o usa una propia. El filtro se aplica antes de las 500 filas de la lista.</td>
<td width="33.3%" valign="top"><strong>03 · Sesiones temporales</strong><br><br>Elige cuánto tiempo tendrás acceso. Al vencer, la lista se cierra y el indexador puede seguir funcionando.</td>
</tr>
</table>

<a id="galeria"></a>
## Galería

<table>
<tr>
<td align="center" width="50%"><img src="docs/assets/screen-exact.png" alt="Rutas de dos archivos con el mismo nombre y una consulta parcial"><br><strong>Nombre exacto y fragmentos</strong><br><sub>Una ruta por resultado en la salida estándar.</sub></td>
<td align="center" width="50%"><img src="docs/assets/screen-format.png" alt="Búsqueda interactiva de videos con la extensión mp4"><br><strong>Una palabra y una extensión</strong><br><sub>La carpeta distingue los nombres repetidos.</sub></td>
</tr>
<tr>
<td align="center" width="50%"><img src="docs/assets/screen-many.png" alt="Lista de planos en PDF y SVG"><br><strong>Varios formatos</strong><br><sub>Combina tantas extensiones como necesites.</sub></td>
<td align="center" width="50%"><img src="docs/assets/screen-session.png" alt="Activación de una sesión, consulta del tiempo restante y bloqueo"><br><strong>Control del tiempo</strong><br><sub>Comprueba el plazo o cierra la sesión antes.</sub></td>
</tr>
</table>

<sub>La portada y la galería son recreaciones de la interfaz con datos de ejemplo. Los colores y la tipografía dependen de tu terminal.</sub>

<a id="instalacion"></a>
## Instalación

El entorno probado es Ubuntu 24.04 x86_64 con [Zig 0.16.0](https://ziglang.org/download/) en el PATH. Para usar la lista necesitas una terminal UTF-8. La acción de <kbd>Enter</kbd> usa Nautilus en una sesión gráfica.

```bash
sudo apt-get install git make pkg-config build-essential libsqlite3-dev libncurses-dev python3 e2fsprogs sudo
git clone https://github.com/DannyBaanks/ZiFind.git
cd ZiFind
zig version
make test
```

El ejecutable queda en `zig-out/bin/zifind`. Para usarlo en esta terminal sin copiar archivos al sistema, añade el directorio al PATH.

```bash
export PATH="$PWD/zig-out/bin:$PATH"
zifind --help
```

> **Antes de indexar**. ZiFind guarda nombres, rutas y metadatos en `~/.zifind`. Incluye los ocultos. Cada búsqueda queda escrita en texto legible en un historial obligatorio de solo anexado. La primera activación usa sudo para aplicar `chattr +a` a ese archivo. Necesitas un sistema de archivos compatible. No escribas secretos en la búsqueda.

<details open>
<summary><strong>Primer recorrido y primera sesión</strong></summary>

```bash
zifind --index
zifind 45m on
zifind -i
```

El primer recorrido puede tardar minutos. Reserva espacio para el índice, el registro WAL y los archivos temporales. El escáner comprueba periódicamente que queden al menos 2 GiB disponibles.

Elige un entero positivo con `s`, `m`, `h` o `d`. Si prefieres que el programa pregunte, usa `zifind on`. La autenticación ocurre en tu terminal. Ejecuta ZiFind con tu cuenta habitual.

</details>

<details>
<summary><strong>Actualización continua y exclusiones</strong></summary>

En lugar de la instantánea puedes dejar un escritor en primer plano y buscar desde otra terminal.

```bash
zifind --watch --interval 21600
```

El intervalo se mide en segundos. El ejemplo reconcilia cada seis horas. Por defecto, el intervalo es de una hora. Al detener el proceso con <kbd>Ctrl</kbd> + <kbd>C</kbd> conservas el último índice confirmado.

Para omitir carpetas por nombre usa `zifind --index --exclude .git --exclude node_modules` con el escritor detenido. Las exclusiones se aplican a esa ejecución. Los enlaces simbólicos se registran sin recorrer sus destinos.

</details>

<a id="consultas"></a>
## Consultas

| Comando | Resultado |
|---|---|
| `zifind informe.pdf` | Nombre exacto en cualquier carpeta indexada. |
| `zifind --contains informe` | Fragmento literal, con mayúsculas y acentos significativos. |
| `zifind -i plano -pdf -svg` | Lista interactiva con archivos PDF o SVG. |
| `zifind -i -tar.gz` | Empieza solo con un formato y escribe para refinar. |
| `zifind --contains notas --type dir` | Solo directorios. También admite `file`, `link` y `other`. |
| `zifind --exact informe.pdf --null` | Rutas separadas por NUL para scripts. |
| `zifind --status` | Cobertura, omisiones y estado de vigilancia. |
| `zifind --history` | Historial de consultas en JSON por línea durante una sesión activa. |
| `zifind --session` | Tiempo restante o estado de bloqueo. |
| `zifind off` | Revoca la sesión. Equivale a `zifind --lock`. |

<details>
<summary><strong>Teclado y salida para scripts</strong></summary>

La lista muestra primero el nombre exacto y después los nombres que contienen el texto. El filtro por formato ignora mayúsculas ASCII y exige el sufijo completo. Por ejemplo, `-mp4` admite `.MP4` y descarta `.mp4.bak`.

- <kbd>Inicio</kbd> y <kbd>Fin</kbd> saltan a los extremos. <kbd>Re Pág</kbd> y <kbd>Av Pág</kbd> cambian de página.
- <kbd>Ctrl</kbd> + <kbd>U</kbd> limpia el texto y mantiene los filtros. <kbd>Esc</kbd> cancela.
- En la CLI, `--details` incluye tipo, tamaño, dispositivo e inode. El resumen de cobertura se escribe en stderr. Una consulta válida sin resultados termina con código cero.

</details>

<a id="arquitectura"></a>
## Arquitectura

<img src="docs/assets/architecture.png" width="100%" alt="Del recorrido de HOME al índice SQLite y la consulta validada, con sesiones e historial de solo anexado">

<details>
<summary><strong>Componentes, estado en disco y recuperación</strong></summary>

| Fuente | Función |
|---|---|
| [scan.zig](scan.zig) | Escaneo inicial, inotify, cambios de ruta y reconstrucción tras perder eventos. |
| [database.zig](database.zig) | SQLite en modo WAL, directorios y entradas por nombre. |
| [main.zig](main.zig) | CLI, filtros y validación de rutas. |
| [tui.zig](tui.zig) | Lista interactiva, navegación y selección en Nautilus. |
| [access.zig](access.zig) | Autenticación, plazo y revocación. |
| [audit.zig](audit.zig) | Verificación del atributo de solo anexado y sincronización del historial. |

Los archivos privados viven bajo `~/.zifind`. El índice es `index.sqlite`, el plazo se guarda en `access`, el bloqueo del escritor en `lock` y las consultas en `searches.jsonl`. Este directorio queda excluido del recorrido.

El servicio limita la cantidad de vigilancias. Los directorios sin vigilancia directa se actualizan al reconciliar. El índice puede quedar atrasado mientras hay cambios. Una consulta comprueba ruta, tipo, dispositivo e inode antes de mostrar resultados. Estos identificadores se pueden reutilizar.

</details>

<a id="pruebas"></a>
## Pruebas y alcance

<details open>
<summary><strong>Qué se verificó</strong></summary>

| Estado | Caso | Evidencia |
|---|---|---|
| DEMONSTRATED | Instantánea, duplicados, permisos, cambio de nombre y recuperación tras desbordar la cola real de inotify. | [Pruebas de integración](test.py) |
| DEMONSTRATED | Flechas, extensiones, selección, cancelación y caducidad en una terminal virtual. Nautilus se sustituye por un receptor de argumentos. | [Pruebas de terminal](test_tui.py) |
| DEMONSTRATED | El ejecutable de producción deniega búsquedas sin el atributo de solo anexado. | [Pruebas del historial](test_audit.py) |
| INFERRED | El tiempo de una consulta parcial variará con el tamaño del índice. | [Plan de consulta](main.zig) |
| NOT_DEMONSTRATED | Alta completa con contraseña real, protección frente a un administrador y cobertura instantánea de todo HOME. | [Límites y operación](GUIA.md) |

`make test` utiliza directorios temporales en `/tmp`, sesiones simuladas y una variante de prueba para el atributo de Linux. Utiliza solo `zig-out/bin/zifind` como programa de uso diario.

Las [mediciones anteriores](verification.txt) corresponden a una versión previa a las sesiones y al historial obligatorio. Los tiempos incluyen un índice caliente y una consulta conocida. La versión actual sincroniza cada consulta con el disco. Para medirla con una sesión activa usa `python3 bench.py "$HOME/Vídeos/ejemplo.mp4" ejemplo` con un archivo que exista. Cada repetición quedará registrada.

</details>

<details>
<summary><strong>Resolver problemas</strong></summary>

| Aviso | Acción |
|---|---|
| `NoIndex` | Crea la primera instantánea con `zifind --index`. |
| `Locked` | Activa una sesión con `zifind on`. |
| `AlreadyIndexing` | Hay un escritor activo. Consulta desde otra terminal. |
| `parcial` | Revisa `zifind --status` para identificar carpetas omitidas. |
| `AuditProtectionLost` | Comprueba los atributos del historial. Conserva el archivo y consulta al administrador si ha cambiado. |
| `LowDiskSpace` | Comprueba el espacio disponible antes de reintentar. |

</details>

## Privacidad y licencia

Las consultas de la CLI y las que la TUI ejecuta tras una pausa se registran incluso sin coincidencias. El historial guarda hora UTC, usuario, origen, modo, texto y filtros. Si el registro falla, se bloquea la búsqueda.

La sesión limita el uso de esta aplicación. Otros procesos de la misma cuenta pueden leer el índice, alterar el estado de la sesión o añadir líneas al historial. Un administrador con permisos suficientes puede retirar la protección de Linux. El descubrimiento de una ruta no concede acceso a su contenido.

Copyright © 2026 DannyBaanks. ZiFind se distribuye bajo la [Licencia Pública General de GNU](LICENSE), versión 3 o cualquier versión posterior, a tu elección (`GPL-3.0-or-later`). Puedes redistribuirlo y modificarlo de acuerdo con sus términos. Se ofrece sin garantía.

Los [componentes de terceros](THIRD_PARTY_NOTICES.md) conservan sus propias licencias.

<div align="center">
  <a href="GUIA.md">Guía de uso</a> &middot; <a href="LICENSE">Licencia</a> &middot; <a href="THIRD_PARTY_NOTICES.md">Componentes de terceros</a> &middot; <a href="#zifind">Volver arriba</a>
</div>
