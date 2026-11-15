pragma SPARK_Mode (On);
with Image_Books;
with Image_FS;
with Image_Hyphens;
with Reader;

package Image_Reader is new Reader (Image_FS, Image_Books, Image_Hyphens);
