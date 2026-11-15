with Ada.Text_IO; use Ada.Text_IO;
with Interfaces; use Interfaces;
with Bytes;
with Font_Buffers;
with Font_Catalog;
with Font_Loader;
with Fat32;
with Truetype;
with Truetype.Identity;
with Cache_Test_Fonts;
with Fallback;

procedure Font_Loader_Check is
   use type Font_Buffers.Handle;
   use type Bytes.Byte_Array_Access;
   Image : Bytes.Byte_Array (0 .. 8 * 512 - 1);
   Fail_Block : Natural := Natural'Last;
   Skip_Failures : Natural := 0;
   Reads : Natural := 0;

   procedure Read_Blocks
     (LBA : Unsigned_32; Data : out Bytes.Byte_Array; Ok : out Boolean)
   is
      Start : constant Natural := Natural (LBA) * 512;
   begin
      Reads := Reads + 1;
      Ok := Start + Data'Length <= Image'Length;
      if Natural (LBA) = Fail_Block then
         if Skip_Failures > 0 then
            Skip_Failures := Skip_Failures - 1;
         else
            Ok := False;
         end if;
      end if;
      Data := (others => 0);
      if Ok then
         Data := Image (Start .. Start + Data'Length - 1);
      end if;
   end Read_Blocks;
   package FS is new Fat32 (Read_Blocks);
   package Fonts is new Font_Loader (FS, "Fonts");
   use type FS.Mount_Status;
   V : FS.Volume;
   Status : FS.Mount_Status;
   Faces : Font_Catalog.List;
   Font, Old_Font, Empty : Truetype.Font;
   Data, Old_Data : Truetype.Data_Ref;
   Ok, Has : Boolean;
   Pick : Font_Catalog.Count_Type := 0;

   procedure LE (At_Byte : Natural; Value : Unsigned_32; Size : Positive := 4) is
   begin
      for I in 0 .. Size - 1 loop
         Image (At_Byte + I) := Unsigned_8 (Shift_Right (Value, 8 * I) and 255);
      end loop;
   end LE;
   procedure Dir_Entry
     (At_Byte : Natural; Name : String; Attr : Unsigned_8;
      Cluster, Size : Unsigned_32)
   is
   begin
      pragma Assert (Name'Length = 11);
      for I in 0 .. 10 loop
         Image (At_Byte + I) := Character'Pos (Name (Name'First + I));
      end loop;
      Image (At_Byte + 11) := Attr;
      LE (At_Byte + 26, Cluster, 2);
      LE (At_Byte + 28, Size);
   end Dir_Entry;

   procedure Mount is
   begin
      FS.Mount (V, Status);
      pragma Assert (Status = FS.OK);
   end Mount;

   procedure Rejected (Size : Unsigned_32; Failure : Natural := Natural'Last) is
   begin
      LE (3 * 512 + 28, Size);
      Fail_Block := Failure;
      Mount;
      Fonts.Load (V, Faces, 1, Font, Data, Ok);
      pragma Assert (not Ok and then Data = Truetype.No_Data);
      pragma Assert (Truetype.Glyph_Index (Font, 65) = 0);
      Fonts.Covers (V, Faces, 1, 65, Has);
      pragma Assert (not Has);
      Fail_Block := Natural'Last;
   end Rejected;
begin
   --  Registry growth, arbitrary bounds, reuse and stale release. Every
   --  occupied slot must retain its bytes across repeated table growth.
   declare
      Handles : array (1 .. 40) of Font_Buffers.Handle;
      Buf : Bytes.Byte_Array_Access;
      Stale : Font_Buffers.Handle;
   begin
      for I in Handles'Range loop
         Buf := new Bytes.Byte_Array'(7 .. 10 => Unsigned_8 (I));
         Font_Buffers.Adopt (Buf, Handles (I), Ok);
         pragma Assert (Ok and then Buf = null);
      end loop;
      for I in Handles'Range loop
         pragma Assert (Font_Buffers.First (Handles (I)) = 7
           and then Font_Buffers.Last (Handles (I)) = 10
           and then Font_Buffers.Length (Handles (I)) = 4);
         for J in 7 .. 10 loop
            pragma Assert (Font_Buffers.Element (Handles (I), J) = Unsigned_8 (I));
         end loop;
      end loop;
      Stale := Handles (1);
      Font_Buffers.Release (Handles (1));
      pragma Assert (not Font_Buffers.Valid (Stale));
      Buf := new Bytes.Byte_Array'(0 .. 1 => 99);
      Font_Buffers.Adopt (Buf, Handles (1), Ok);
      pragma Assert (Ok and then Handles (1) /= Stale);
      Font_Buffers.Release (Stale);
      pragma Assert (Font_Buffers.Valid (Handles (1))
        and then Font_Buffers.Element (Handles (1), 0) = 99);
      for H of Handles loop
         Font_Buffers.Release (H);
      end loop;
   end;

   --  A tiny synthetic FAT32 volume: boot, FAT, root, Fonts, font bytes.
   --  Only filesystem fields used by Fat32 are present; no host tools needed.
   Image (0) := 16#EB#;
   LE (11, 512, 2);
   Image (13) := 1;
   LE (14, 1, 2);
   Image (16) := 1;
   LE (32, 8);
   LE (36, 1);
   LE (44, 2);
   Image (510) := 16#55#;
   Image (511) := 16#AA#;
   for I in 0 .. 7 loop
      LE (512 + I * 4, 16#0FFFFFFF#);
   end loop;
   Dir_Entry (2 * 512, "FONTS      ", 16#10#, 3, 0);
   Dir_Entry (3 * 512, "VALID   TTF", 16#20#, 4, 320);
   Data := Cache_Test_Fonts.Rectangle (65, 252);
   for I in 0 .. 319 loop
      Image (4 * 512 + I) := Font_Buffers.Element (Data, I);
   end loop;
   Font_Buffers.Release (Data);
   Font_Catalog.Consider (Faces, "valid.ttf", 320);
   Mount;
   Fonts.Covers (V, Faces, 1, 65, Has);
   pragma Assert (Has);
   Fonts.Covers (V, Faces, 1, 66, Has);
   pragma Assert (not Has);
   Fonts.Smallest_Covering (V, Faces, 65, 0, Pick);
   pragma Assert (Pick = 1);
   Fonts.Smallest_Covering (V, Faces, 65, 1, Pick);
   pragma Assert (Pick = 0);
   Fonts.Load (V, Faces, 1, Font, Data, Ok);
   pragma Assert (Ok and then Truetype.Glyph_Index (Font, 65) = 1);
   Old_Font := Font;
   Old_Data := Data;
   Fonts.Free (Data);
   pragma Assert (Data = Truetype.No_Data and then not Font_Buffers.Valid (Old_Data));
   pragma Assert (Truetype.Glyph_Index (Old_Font, 65) = 0);
   Fonts.Load (V, Faces, 1, Font, Data, Ok);
   pragma Assert (Ok and then not Truetype.Identity.Same_Face (Font, Old_Font));
   Fonts.Free (Old_Data);
   pragma Assert (Truetype.Glyph_Index (Font, 65) = 1);
   Fonts.Free (Data);

   --  Loading/reusing/releasing a fallback exercises ownership across calls.
   Pick := 0;
   Fonts.Choose_Fallback (V, Faces, 65, Empty, Empty, 0, Font, Data, Pick);
   pragma Assert (Pick = 1 and then Font_Buffers.Valid (Data));
   Old_Data := Data;
   Fonts.Choose_Fallback (V, Faces, 65, Empty, Empty, 0, Font, Data, Pick);
   pragma Assert (Data = Old_Data);
   Old_Font := Font;
   Fonts.Choose_Fallback (V, Faces, 65, Empty, Old_Font, 1, Font, Data, Pick);
   pragma Assert (Pick = 0 and then Data = Truetype.No_Data);
   Fallback.Clear;

   --  The header read succeeds; fail only the second, cmap-only read.
   Fail_Block := 4;
   Skip_Failures := 1;
   Mount;
   Fonts.Covers (V, Faces, 1, 65, Has);
   pragma Assert (not Has and then Skip_Failures = 0);
   Fail_Block := Natural'Last;
   Rejected (0);
   Rejected (16#FFFFFFFF#);
   Rejected (1000); -- premature end of cluster chain
   Rejected (320, 4); -- device read failure
   Rejected (8); -- short sfnt header
   LE (3 * 512 + 28, 320);
   Image (4 * 512 + 119) := 255; -- cmap offset 511, outside file
   Mount;
   Fonts.Covers (V, Faces, 1, 65, Has);
   pragma Assert (not Has);
   Image (4 * 512 + 119) := 24; -- restore offset 280
   Image (4 * 512 + 1) := 0; -- corrupt sfnt signature
   Rejected (320);
   Put_Line ("font loader: storage growth/reuse, stale handles, FAT loading, cmap, fallback and failures passed");
end Font_Loader_Check;
