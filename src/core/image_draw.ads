with Bytes;
with Mono_Frame;

--  A book's image on the screen: a binary greyscale PGM (P5, one byte a
--  pixel), dithered as it is drawn (Floyd-Steinberg).  In grey, to four
--  levels: black, the two greys marked in Masks the way
--  Glyph_Cache.Draw_Grey marks grey text, and white; otherwise to black
--  and white.  The converter that puts images into books makes them the
--  column's width or narrower, so they are drawn at their own size.
package Image_Draw
  with SPARK_Mode => On
is
   --  The size Data says it has, and where its pixels start; Ok is False
   --  when Data is not such a PGM, or is shorter than its pixels.
   procedure Header
     (Data   : Bytes.Byte_Array;
      W, H   : out Natural;
      Pixels : out Natural;
      Ok     : out Boolean);

   --  Draw the PGM in Data centred between Left and Left + Width, its top
   --  at Top, at most Max_H rows of it.  Ok is False (and nothing drawn)
   --  when Header refuses Data.  Pixels off the screen are dropped.
   procedure Draw
     (Fr     : in out Mono_Frame.Frame;
      Masks  : in out Mono_Frame.Grey_Masks;
      Grey   : Boolean;
      Data   : Bytes.Byte_Array;
      Left, Width, Top, Max_H : Natural;
      Ok     : out Boolean);

end Image_Draw;
