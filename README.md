# DŌZO · Sistema POS by PayPos

Sistema de punto de venta para el resto bar DŌZO: mesas, pedidos desde el celular de los meseros, comandas impresas en cocina y barra, precuenta, cobro en caja y cierre de caja con cuadre.

## Cómo funciona

- **Supabase** (proyecto `PayPos`) guarda todo y sincroniza en tiempo real los celulares, la caja y las laptops de impresión.
- Las tablas y funciones del POS usan el prefijo `pos_` para no mezclarse con otras tablas del proyecto.
- **Triggers en la base de datos:**
  - Al **enviar una comanda** se crea un trabajo de impresión: la comida va a **cocina** y las bebidas a **barra**.
  - Al **pedir la cuenta** se imprime la **precuenta en barra**, con espacio para que el cliente anote NIT/CI, nombre y correo.
  - Al **cobrar** se imprime la nota de venta en **caja**; al **cerrar caja**, el reporte del cierre.
- **Estación de impresión:** una laptop con la Epson abre el sistema, activa la estación en **Ajustes** y se queda escuchando: imprime sola lo que le toca.

## Roles (todos entran con usuario y contraseña)

| Rol | Puede |
|---|---|
| Mesero | Abrir mesas, tomar pedidos, enviar comandas, pedir la cuenta |
| Caja | Todo lo del mesero + cobrar, abrir/cerrar caja, movimientos de efectivo, Ajustes |
| Administrador | Todo lo anterior + gestionar usuarios y contraseñas, dejar todo en cero |

El cobro y la caja se validan **también en la base de datos**: aunque alguien manipule la app, un usuario mesero no puede cobrar.

### Usuarios iniciales (¡cambia las contraseñas en Ajustes → Usuarios del personal!)

| Usuario | Contraseña inicial | Rol |
|---|---|---|
| `dozo` (o `Dōzo`) | `dozo1` | Administrador |
| `mesero1` … `mesero5` | `mesero1` … `mesero5` (igual que el usuario) | Mesero |

- Contraseñas cifradas; la app guarda solo una llave de sesión que vence a las 16 horas.
- 5 intentos fallidos bloquean al usuario por 5 minutos.
- Cada persona puede cambiar su contraseña desde **"Cambiar mi contraseña"** en la barra lateral.

## Configurar la impresora de cada área

1. Instala la Epson en la laptop, ponla como **impresora predeterminada** y elige papel de **80 mm**.
2. Crea un acceso directo de Google Chrome y en **Destino** agrega al final: `--kiosk-printing` (así imprime sin mostrar la ventana).
3. Abre el sistema con ese acceso directo, entra con un usuario de caja o administrador.
4. **Ajustes → Este equipo como estación de impresión**: actívala, ponle nombre (ej. "Laptop cocina") y marca qué imprime.
5. Toca **Imprimir página de prueba**. Deja esa ventana abierta durante el servicio.

## Base de datos

- `supabase/migrations/001_doza_pos.sql`: tablas, triggers, funciones protegidas por sesión, seguridad (RLS) y tiempo real.
- `supabase/migrations/002_seed.sql`: menú, 16 mesas y personal inicial.
- `supabase/migrations/003_usuario_contrasena.sql`: ingreso con usuario y contraseña, sesiones y bloqueo por intentos.

## Abrir en Replit

1. **Import from GitHub** → `sopglide2/D-zo` → **Run**.
2. Para traer cambios: **Git → Sync Changes**.

## Modo demostración

Si el sistema se abre sin conexión a Supabase (por ejemplo, en la vista previa de Claude), funciona en **modo demostración**: los datos quedan solo en ese equipo. En los equipos del local, si se corta internet, el sistema muestra "Conectando…" y reintenta solo.

## Pendiente

- **Factura SIAT:** el sistema guarda los datos del cliente y emite nota de venta. Para facturar ante Impuestos Nacionales hay que conectar un sistema de facturación autorizado (propio certificado o proveedor).


## Impresoras de red sin computadora (Epson Server Direct Print)

Cocina y barra pueden tener **solo la impresora**, sin laptop. La impresora consulta cada 3 segundos la
Edge Function `pos-print` de Supabase e imprime sola lo que le toca.

- Modelos compatibles: TM-m30II-NT/S/SL, TM-m30III, TM-m50/m50II, TM-T88VI/VII, TM-L100 (WiFi o cable de red).
  **La TM-T20III no es compatible.**
- Configuración: Ajustes → *Impresoras de red* → (administrador) *Ver direcciones para configurar*. Copia la dirección
  de cada área y pégala en la página web de la impresora → *Server Direct Print* → URL, con intervalo de 3 s.
- Si una impresora de red está conectada, las estaciones con laptop no imprimen esa área (no sale doble).
- Si algo falla (sin papel, tapa abierta), el trabajo vuelve a la cola y se reintenta.
- Impresoras USB: se siguen usando con la estación de impresión del navegador (ej. en caja).

Archivos: `supabase/functions/pos-print/` y `supabase/migrations/004_impresoras_red_entregas.sql`.

## Entregas y alerta de demora

- El cocinero deja el plato en el pase con su comanda (MESA en grande) y avisa con el timbre o reloj de llamado.
- El mesero toca **Entregado** en *Entregas* (en su celular, filtrado por "Mis mesas").
- Si una comanda pasa **20 minutos** sin entregarse, aparece una alerta roja en todos los equipos y el celular vibra.


## Puente de impresión en Node.js (recomendado: impresoras USB)

La laptop con las impresoras USB de cocina y barra ejecuta el programa de la carpeta [`puente/`](puente/LEEME.md).
Pregunta a Supabase cada 2 segundos, toma los trabajos de su área (`pos_claim_job`) y los imprime en ESC/POS.
Si la impresora falla, los devuelve a la cola (`pos_unclaim_job`). Avisa que está encendido con `pos_bridge_ping`,
lo que se ve en Ajustes → *Puente de impresión*. Instrucciones paso a paso: `puente/LEEME.md`.
