pragma SPARK_Mode (On);
with Image_FS;
with Zip_Archives;

package Image_Archives is new Zip_Archives (Image_FS);
