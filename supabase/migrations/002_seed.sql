-- Datos iniciales del DŌZO: menú, mesas y personal
insert into public.pos_products(id,name,category,price,station,sort) values
  ('e1','Alitas BBQ (8u)','Entradas',45,'cocina',0),
  ('e2','Tequeños (6u)','Entradas',32,'cocina',1),
  ('e3','Papas rústicas','Entradas',25,'cocina',2),
  ('e4','Tabla de picadas','Entradas',85,'cocina',3),
  ('p1','Pique macho','Platos',70,'cocina',4),
  ('p2','Silpancho','Platos',48,'cocina',5),
  ('p3','Hamburguesa de la casa','Platos',55,'cocina',6),
  ('p4','Lomo a la pimienta','Platos',78,'cocina',7),
  ('p5','Pasta al pesto','Platos',50,'cocina',8),
  ('c1','Paceña 620 ml','Cervezas',22,'barra',9),
  ('c2','Huari 620 ml','Cervezas',25,'barra',10),
  ('c3','Potosina 620 ml','Cervezas',22,'barra',11),
  ('c4','Chopp artesanal','Cervezas',28,'barra',12),
  ('t1','Chuflay','Tragos',35,'barra',13),
  ('t2','Mojito','Tragos',38,'barra',14),
  ('t3','Fernet con cola','Tragos',35,'barra',15),
  ('t4','Pisco sour','Tragos',40,'barra',16),
  ('t5','Cuba libre','Tragos',35,'barra',17),
  ('s1','Coca-Cola 500 ml','Sin alcohol',12,'barra',18),
  ('s2','Limonada','Sin alcohol',15,'barra',19),
  ('s3','Agua sin gas','Sin alcohol',10,'barra',20),
  ('s4','Mocochinchi','Sin alcohol',12,'barra',21)
on conflict (id) do update set name=excluded.name,category=excluded.category,price=excluded.price,station=excluded.station,sort=excluded.sort;
insert into public.pos_tables(id,zone,sort) values
  ('S1','Salón',0),
  ('S2','Salón',1),
  ('S3','Salón',2),
  ('S4','Salón',3),
  ('S5','Salón',4),
  ('S6','Salón',5),
  ('S7','Salón',6),
  ('S8','Salón',7),
  ('B1','Barra',8),
  ('B2','Barra',9),
  ('B3','Barra',10),
  ('B4','Barra',11),
  ('T1','Terraza',12),
  ('T2','Terraza',13),
  ('T3','Terraza',14),
  ('T4','Terraza',15)
on conflict (id) do nothing;
-- Personal inicial (CAMBIAR LOS PIN después de la primera prueba)
insert into public.pos_staff(name,role,pin_hash)
select v.name, v.role, extensions.crypt(v.pin, extensions.gen_salt('bf'))
from (values ('Administrador','admin','1234'),('Caja','caja','1111'),('Ana','mesero','2001'),('Luis','mesero','2002'),('Carla','mesero','2003')) v(name,role,pin)
where not exists (select 1 from public.pos_staff);
