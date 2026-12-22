# Session Dock

Panel flotante para macOS. Muestra las sesiones de Claude Code que terminaron o te esperan, avisa por voz y te lleva a ellas.

![Panel con sesiones de ejemplo](docs/panel.png)

Proyecto no oficial, sin relación con Anthropic. "Claude" es marca de Anthropic.

## Requisitos
- macOS 14 o posterior con Apple silicon.
- Xcode o sus Command Line Tools, y Python 3.
- Claude Code en la app de escritorio. En Terminal, el clic solo trae la ventana al frente.

## Uso
- Instalar o actualizar: `./scripts/install.sh`
- Probar: `./scripts/build.sh && python3 tests/test_hook.py` y `./scripts/test_panel.sh`
- Quitar los hooks: `python3 scripts/hooks.py uninstall`

## Cómo funciona
1. Los hooks de `~/.claude/settings.json` llaman a `session-dock-hook`.
2. Ese programa guarda el estado en `~/Library/Application Support/SessionDock/sessions`. No sale nada del Mac.
3. La app lee esos archivos y los datos de sesión de la app de Claude (formato interno, puede cambiar).

## Privacidad
- La app no usa la red.
- Guarda en tu Mac, por sesión: la carpeta, el estado y un resumen corto del último mensaje o pregunta.
- De un permiso guarda la herramienta y su descripción, no el comando.
- El instalador modifica `~/.claude/settings.json` y antes deja un respaldo en la misma carpeta.

## Colores
- Azul: en proceso. Naranjo: terminó. Morado: pide permiso o pregunta. Rojo: error.

## Mover el panel
- Arrastra los puntitos a cualquier parte. Cerca de un borde se pega; para soltarlo, aléjalo un poco. Recuerda el lugar.
- Sin arrastrar: engranaje, Posición.
- Para que no se mueva: engranaje, Bloquear posición.

## Reglas
- Lo terminado se quita al responder o con ✓. Abrir la sesión no lo quita, pero la voz deja de insistir.
- Para que también se quite al abrirla: engranaje, desmarca Mantener sesiones al abrirlas.
- Un permiso o una pregunta se quita al responder o con ✓.
- La voz repite cada 10 minutos, 3 veces como máximo. No habla si Claude está al frente.
- El panel se abre solo cuando hay algo nuevo, salvo que Claude esté al frente. Ahí solo cambia el contador.

## Licencia
MIT. Ver [LICENSE](LICENSE).
