-- 006: personal definitivo: 1 administrador y 5 meseros
-- Administrador: usuario dozo / contraseña dozo1 · Meseros: mesero1..mesero5 / mesero1..mesero5
-- (Cambiar estas contraseñas desde el sistema: Ajustes / "Cambiar mi contraseña")

delete from public.pos_auth_sessions;
delete from public.pos_staff;

insert into public.pos_staff(name, username, role, pin_hash, active) values
  ('Dōzo',     'dozo',    'admin',  extensions.crypt('dozo1',   extensions.gen_salt('bf')), true),
  ('Mesero 1', 'mesero1', 'mesero', extensions.crypt('mesero1', extensions.gen_salt('bf')), true),
  ('Mesero 2', 'mesero2', 'mesero', extensions.crypt('mesero2', extensions.gen_salt('bf')), true),
  ('Mesero 3', 'mesero3', 'mesero', extensions.crypt('mesero3', extensions.gen_salt('bf')), true),
  ('Mesero 4', 'mesero4', 'mesero', extensions.crypt('mesero4', extensions.gen_salt('bf')), true),
  ('Mesero 5', 'mesero5', 'mesero', extensions.crypt('mesero5', extensions.gen_salt('bf')), true);
