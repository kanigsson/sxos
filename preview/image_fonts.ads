pragma SPARK_Mode (On);
with Font_Loader;
with Image_FS;
with Image_Scan;

package Image_Fonts is new Font_Loader
  (Image_FS, Image_Scan.Fonts_Folder);
