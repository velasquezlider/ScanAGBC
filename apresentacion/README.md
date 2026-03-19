# Presentacion ScanAGBC

## Uso rapido
1. Conecta el dispositivo Android por USB y habilita depuracion USB.
2. Ejecuta `scrcpy` en otra terminal.
3. Inicia el servidor desde la carpeta `apresentacion`:
   - `python3 ../scripts/presentacion_server.py --host 0.0.0.0 --port 8080 --root .`
4. Abre el host (control):
   - `http://localhost:8080/?room=demo&host=1`
5. Abre viewers en la misma red:
   - `http://TU_IP_LOCAL:8080/?room=demo&viewer=1&stream=lite`
6. En el host, usa **Capturar pantalla** y elige la ventana de `scrcpy`.

## URLs recomendadas
- Host:
  - `http://localhost:8080/?room=demo&host=1`
- Viewer:
  - `http://TU_IP_LOCAL:8080/?room=demo&viewer=1&stream=lite`

## Primera diapositiva (QR dinamico)
- La primera diapositiva muestra un QR para unirse como viewer.
- Si abriste host con `localhost`, la app consulta `/server/info` y reemplaza automaticamente por la IP LAN real.
- Si cambias de red, reinicia el servidor y recarga la presentacion para regenerar QR con la nueva IP.

## Sincronizacion
- El host controla las diapositivas.
- Los viewers solo visualizan (sin botones ni teclado de navegacion).
- Estado en pantalla:
  - `HOST SYNC OK` / `VIEW SYNC OK`: sincronizacion activa.
  - `SIN CONEXION`: el cliente no alcanza el endpoint de sync.
- Parametros utiles:
  - `sync=0` desactiva sincronizacion.
  - `rtc=0` desactiva WebRTC (usa fallback por frames HTTP).

## Captura en vivo
- Por defecto usa WebRTC para menor latencia.
- Fallback de compatibilidad disponible (frames HTTP).
- Si la captura se corta o queda congelada:
  - detener y volver a iniciar **Capturar pantalla**.
  - verificar que `scrcpy` siga abierto.

## Responsive (viewers)
- En celular viewer se ocultan controles y panel de dispositivo para mostrar solo diapositivas.
- Layout optimizado para portrait y landscape.
- En landscape de viewer:
  - footer oculto para ganar espacio.
  - tarjetas/texto compactados.
  - diapositiva de detalle de datos (barcode) ajustada para que no se rompa.
- Se deja un scroll minimo en movil para permitir gesto de recarga.

## Verificacion de red
- Prueba desde otro equipo:
  - `http://TU_IP_LOCAL:8080/sync/state?room=demo`
- Debe devolver JSON.

## Teclas (host)
- `→`, `↓`, `PageDown`, `Espacio`, `Enter`: siguiente.
- `←`, `↑`, `PageUp`, `Backspace`: anterior.
