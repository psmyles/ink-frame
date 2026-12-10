-- Larger photos (shared/api/openapi.yaml 2.4.0): the reTerminal E1003's 1872×1404 in
-- 16 greys has 6.8× the E1002's pixels, and its dithered PNGs measured 220–790 KB on
-- 16 real photos (app/test/imaging/grey_bench_test.dart). The limit per photo goes
-- from 512 KiB to 2 MiB, over any 4-bit PNG of that size (~1.3 MB uncompressed), so
-- no photo for it can be refused as too large: the bucket, images.bytes and app-api's
-- MAX_IMAGE_BYTES.

update storage.buckets set file_size_limit = 2097152 where id = 'frame-images';

alter table public.images drop constraint images_bytes_check;
alter table public.images add constraint images_bytes_check check (bytes between 1 and 2097152);
