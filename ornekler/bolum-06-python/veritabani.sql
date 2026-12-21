CREATE TABLE kitaplar (
  id     serial PRIMARY KEY,
  ad     text NOT NULL,
  yazar  text NOT NULL,
  fiyat  numeric(8,2) NOT NULL,
  stok   integer NOT NULL
);
INSERT INTO kitaplar (ad, yazar, fiyat, stok) VALUES
  ('İnce Memed', 'Yaşar Kemal', 320.00, 40),
  ('Tutunamayanlar', 'Oğuz Atay', 450.00, 25),
  ('Kürk Mantolu Madonna', 'Sabahattin Ali', 180.00, 60),
  ('Saatleri Ayarlama Enstitüsü', 'Ahmet Hamdi Tanpınar', 290.00, 30),
  ('Sefiller', 'Victor Hugo', 520.00, 3);
