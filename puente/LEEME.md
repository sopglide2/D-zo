# Puente de impresión DŌZO · PayPos

Programa en **Node.js** para la laptop que tiene las impresoras **USB**. Cuando un mesero o la caja envía un
pedido, Supabase guarda el trabajo de impresión y el puente lo imprime solo en la impresora de esa área:

| Lo que se imprime | Dónde sale |
|---|---|
| Comanda de comida (todo lo que se cocina) | Cocina |
| Comanda de bebidas (refrescos, cócteles, cervezas) | Barra |
| Precuenta ("Pedir cuenta") | Barra |
| Nota de venta y cierre de caja | Caja (opcional; si no, la estación del navegador en caja) |

Ejemplo: hamburguesa + alitas + limonada → en cocina sale una comanda con la hamburguesa y las alitas; en barra,
otra con la limonada.

No usa librerías: solo hace falta **Node.js 18 o más nuevo**. Pregunta a Supabase cada 2 segundos, así que
la comanda sale en 1 a 3 segundos.

## Instalación (una sola vez, en la laptop)

1. **Instala las impresoras USB** con el driver de Epson (Epson Advanced Printer Driver), papel de **80 mm**.
   Imprime una página de prueba desde Windows para confirmar que funcionan.
2. **Instala Node.js** (versión LTS) desde https://nodejs.org. Deja las opciones por defecto.
3. **Copia la carpeta `puente`** a la laptop, por ejemplo en `C:\DOZO\puente`.
4. Abre esa carpeta, haz clic en la barra de dirección, escribe `cmd` y presiona Enter. Se abre una ventana negra.
5. Escribe:
   ```
   node puente.js --listar
   ```
   Aparece la lista de impresoras. Anota el **nombre exacto** de la de cocina y la de barra.
6. Copia `config.ejemplo.json` y renombra la copia como **`config.json`**. Ábrelo con el Bloc de notas y cambia:
   - `"nombre"`: cómo se llama esta laptop (ej. `"Laptop cocina"`).
   - En `"cocina"` y `"barra"`: el `"nombre"` exacto de cada impresora.
   - Si no hay impresora de caja en esta laptop, no agregues `"caja"`.
7. Prueba cada impresora:
   ```
   node puente.js --prueba cocina
   node puente.js --prueba barra
   ```
8. Haz doble clic en **`iniciar.bat`**. Debe decir *Conectado a Supabase*. En el sistema, Ajustes → *Puente de
   impresión* debe mostrar **Conectada** en cocina y barra.
9. Para que trabaje **en segundo plano, sin ventana**, y arranque solo al encender la laptop: doble clic en **`inicio-automatico.bat`** (una sola vez).
   Para ver si está trabajando: `type puente.log`. Para apagarlo: `taskkill /im node.exe /f`.

## Recomendaciones

- La laptop debe quedar **encendida y con internet**. En Windows: Configuración → Sistema → Energía →
  *Suspender: Nunca* (enchufada). Si se cierra la tapa, que no se suspenda.
- Si una impresora se queda sin papel o se apaga, el trabajo **no se pierde**: vuelve a la cola y se imprime
  cuando la impresora vuelve.
- Lo que va pasando se guarda en `puente.log`.
- No actives la "estación de impresión" del navegador para las mismas áreas: el puente ya las imprime.

## Opciones de `config.json`

| Opción | Para qué |
|---|---|
| `columnas` | 48 para papel de 80 mm. Si las líneas salen cortadas, usa 42. |
| `acentos` | `true` imprime á, é, ñ. Si salen símbolos raros, pon `false`. |
| `copiasComanda` | Cuántas copias de cada comanda (por impresora). |
| `tipo` | `windows` (USB instalada en Windows), `red` (con `ip`, puerto 9100), `archivo` (`ruta`, ej. `/dev/usb/lp0`), `cups` (Linux/Mac). |

## Si algo no imprime

- *No se encontró la impresora*: el nombre en `config.json` no coincide. Usa `node puente.js --listar`.
- *Sin conexión con Supabase*: revisa el internet de la laptop. El puente reintenta solo.
- Sale texto raro en vez del ticket: en las propiedades de la impresora de Windows, en *Opciones avanzadas*,
  desactiva *Habilitar características de impresión avanzadas*.
