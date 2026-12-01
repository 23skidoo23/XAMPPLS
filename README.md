# Motor MySQL XAMPP

<p align="center">
  <img src="docs/demo.gif" alt="Conductor manejando con el logo de XAMPP en el tablero" width="360">
</p>

Sonido de auto para el MySQL de XAMPP (`mysqld.exe`):

1. **Mientras MySQL carga** suena en bucle el intento de arranque (`intento.wav`, "rrr-rrr-rrr").
2. **Cuando MySQL ya acepta conexiones** (puerto de `my.ini`, normalmente 3306) el motor enciende (`arranque.wav`).
3. **Si MySQL se cierra mientras carga**, el intento se corta y suena `fallo.wav` (el motor de arranque que se apaga).

`intento.wav` y `fallo.wav` salen del audio "Sonido de camioneta intentando arrancar".
`arranque.wav` sale de `arrancar.mp3`, ecualizado para sonar como el intento y empezando con el mismo "rrr" para que la transición no se note.
El intento sintetizado original está en `intento-sintetico.wav`.

## Uso

```powershell
# Escuchar el sonido
powershell -ExecutionPolicy Bypass -File .\motor-mysql.ps1 -Probar

# Vigilar MySQL (deja la ventana abierta; Ctrl+C para salir)
powershell -ExecutionPolicy Bypass -File .\motor-mysql.ps1

# Que se ejecute oculto cada vez que inicias Windows
powershell -ExecutionPolicy Bypass -File .\motor-mysql.ps1 -InstalarInicio
# ...y para quitarlo
powershell -ExecutionPolicy Bypass -File .\motor-mysql.ps1 -QuitarInicio
```

Para ejecutarlo oculto sin reiniciar, haz doble clic en `iniciar-oculto.vbs`.

## Tablero (sin abrir XAMPP)

Doble clic en `abrir-panel.vbs`: abre un tablero con un botón **ENGINE START/STOP** para MySQL y otro para Apache.

- Gris = apagado, ámbar parpadeando = arrancando/apagando, verde = encendido, rojo = no arrancó.
- También muestra lo que prendas o apagues desde el panel de XAMPP.
- Al abrirse lanza los vigilantes de sonidos (uno para MySQL y otro para Apache, `-Proceso httpd`) si no estaban corriendo.
- Si Apache queda en rojo, revisa que nada más use el puerto 80 (por ejemplo IIS: `iisreset /stop` como administrador).
- Cerrar el tablero **no** apaga los servicios.
- MySQL se apaga con `mysqladmin -u root shutdown`; si root tiene contraseña, a los 8 s se fuerza el cierre (como hace XAMPP).

`.\panel-auto.ps1 -Autoprueba` revisa la lógica de estados.

## Cambiar el sonido

- Reemplaza `intento.wav` o `fallo.wav` por cualquier `.wav` que quieras, o usa `-SonidoIntento C:\ruta\a.wav`.
- `arranque.wav` es opcional: si lo borras, cuando MySQL inicia el intento solo se detiene.
- `-Generar` vuelve a crear `intento-sintetico.wav` (no toca tus sonidos).
- `-Probar -ProbarFallo` reproduce el intento y luego el fallo.
- `-IntentoMinimoMs 1500`: tiempo mínimo que suena el intento aunque MySQL cargue muy rápido (por defecto 0: el arranque suena justo cuando MySQL está listo).
