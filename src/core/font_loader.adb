with Ada.Unchecked_Deallocation;
with Interfaces;

with Bytes;
with Font_Buffers;
with Fallback;
with Glyph_Cache;

package body Font_Loader with SPARK_Mode => On is
   use type Bytes.Byte_Array_Access;

   procedure Release is new Ada.Unchecked_Deallocation
     (Bytes.Byte_Array, Bytes.Byte_Array_Access);

   procedure Load
     (V     : in out FS.Volume;
      Faces : Font_Catalog.List;
      Face  : Font_Catalog.Index;
      Font  : out Truetype.Font;
      Data  : out Truetype.Data_Ref;
      Ok    : out Boolean)
   is
      use type Interfaces.Unsigned_32;
      F     : FS.File;
      Count : Natural;
      Buf   : Bytes.Byte_Array_Access with Relaxed_Initialization;
      Empty : Truetype.Font;
   begin
      Data := Truetype.No_Data;
      Font := Empty;
      FS.Open (V, Fonts_Folder & "/" & Font_Catalog.File_Name (Faces, Face),
               F, Ok);
      if not Ok or else FS.Size (F) = 0
        or else FS.Size (F) > Font_Buffers.Max_Data
      then
         Ok := False;
         return;
      end if;
      begin
         Buf := new Bytes.Byte_Array (0 .. Natural (FS.Size (F)) - 1);
      exception
         when Storage_Error =>
            --  No free block that large (the heap may be fragmented).
            Ok := False;
            return;
      end;
      pragma Warnings
        (GNATprove, Off, """F"" is set by ""Read"" but not used*",
         Reason => "the file cursor is not needed after this final read");
      FS.Read (V, F, 0, Buf.all, Count, Ok);
      pragma Warnings
        (GNATprove, On, """F"" is set by ""Read"" but not used*");
      if Ok and then Count = Buf'Length then
         Font_Buffers.Adopt (Buf, Data, Ok);
         if Ok then
            Truetype.Open (Data, Font, Ok);
         end if;
      else
         Ok := False;
      end if;
      --  Only a failed read/adoption leaves storage here. Complete the
      --  partial-read initialization model before deallocation, in place.
      if Buf /= null then
         Buf.all := (others => 0);
         Release (Buf);
      end if;
      if not Ok then
         Font_Buffers.Release (Data);
         Font := Empty;
      end if;
   end Load;

   procedure Load
     (V     : in out FS.Volume;
      Faces : Font_Catalog.List;
      Face  : Font_Catalog.Index;
      Font  : out Truetype.Font;
      Ok    : out Boolean)
   is
      Data : Truetype.Data_Ref;
   begin
      pragma Warnings
        (GNATprove, Off, """Data"" is set by ""Load"" but not used*",
         Reason => "the permanent Font retains its registry handle");
      Load (V, Faces, Face, Font, Data, Ok);
      pragma Warnings
        (GNATprove, On, """Data"" is set by ""Load"" but not used*");
   end Load;

   procedure Covers
     (V      : in out FS.Volume;
      Faces  : Font_Catalog.List;
      Face   : Font_Catalog.Index;
      Code   : Interfaces.Unsigned_32;
      Result : out Boolean)
   is
      use type Interfaces.Unsigned_32;
      --  Room for a directory of 256 tables; fonts have some 20.
      Header : Bytes.Byte_Array (0 .. 12 + 16 * 256 - 1)
        with Relaxed_Initialization;
      --  No real cmap comes near this (Noto Sans KR's: 29 KB).
      Max_Cmap : constant := 1024 * 1024;
      F       : FS.File;
      Count   : Natural;
      Ok      : Boolean;
      Off, Len : Natural;
      Cmap    : Bytes.Byte_Array_Access with Relaxed_Initialization;
      Probe   : Truetype.Font;
      Data    : Truetype.Data_Ref;
   begin
      Result := False;
      FS.Open (V, Fonts_Folder & "/" & Font_Catalog.File_Name (Faces, Face),
               F, Ok);
      if not Ok then
         return;
      end if;
      FS.Read (V, F, 0, Header, Count, Ok);
      if not Ok or else Count = 0 then
         return;
      end if;
      Truetype.Find_Cmap (Header (0 .. Count - 1), Off, Len, Ok);
      if not Ok or else Len > Max_Cmap
        or else Interfaces.Unsigned_32 (Off) > FS.Size (F)
        or else Interfaces.Unsigned_32 (Len)
                > FS.Size (F) - Interfaces.Unsigned_32 (Off)
      then
         return;
      end if;
      begin
         Cmap := new Bytes.Byte_Array (0 .. Len - 1);
      exception
         when Storage_Error =>
            return;
      end;
      pragma Warnings
        (GNATprove, Off, """F"" is set by ""Read"" but not used*",
         Reason => "the file cursor is not needed after this final read");
      FS.Read (V, F, Interfaces.Unsigned_32 (Off), Cmap.all, Count, Ok);
      pragma Warnings
        (GNATprove, On, """F"" is set by ""Read"" but not used*");
      if Ok and then Count = Len then
         Font_Buffers.Adopt (Cmap, Data, Ok);
         if Ok then
            Truetype.Open_Cmap (Data, Probe, Ok);
            Result := Ok and then Truetype.Glyph_Index (Probe, Code) /= 0;
            pragma Warnings
              (GNATprove, Off, """Data"" is set by ""Release"" but not used*",
               Reason => "the temporary cmap handle has been released");
            Font_Buffers.Release (Data);
            pragma Warnings
              (GNATprove, On, """Data"" is set by ""Release"" but not used*");
         end if;
      end if;
      --  Only a failed read/adoption leaves storage here. Complete the
      --  partial-read initialization model before deallocation, in place.
      if Cmap /= null then
         Cmap.all := (others => 0);
         Release (Cmap);
      end if;
   end Covers;

   procedure Smallest_Covering
     (V      : in out FS.Volume;
      Faces  : Font_Catalog.List;
      Code   : Interfaces.Unsigned_32;
      Except : Font_Catalog.Count_Type;
      Face   : out Font_Catalog.Count_Type)
   is
      use type Interfaces.Unsigned_32;
      Has : Boolean;
   begin
      Face := 0;
      for I in 1 .. Faces.Count loop
         pragma Loop_Invariant (Face < I);
         if I /= Except
           and then (Face = 0
                     or else Faces.Faces (I).Size < Faces.Faces (Face).Size)
         then
            Covers (V, Faces, I, Code, Has);
            if Has then
               Face := I;
            end if;
         end if;
      end loop;
   end Smallest_Covering;

   procedure Choose_Fallback
     (V         : in out FS.Volume;
      Faces     : Font_Catalog.List;
      Code      : Interfaces.Unsigned_32;
      Interface_Font, Reading : Truetype.Font;
      Read_Face : Font_Catalog.Count_Type;
      Font      : in out Truetype.Font;
      Data      : in out Truetype.Data_Ref;
      Face      : in out Font_Catalog.Count_Type)
   is
      use type Truetype.Data_Ref;
      Pick : Font_Catalog.Count_Type;
      Ok   : Boolean;
   begin
      Fallback.Clear;
      if Truetype.Glyph_Index (Reading, Code) /= 0 then
         Fallback.Add (Reading);
      elsif Truetype.Glyph_Index (Interface_Font, Code) = 0 then
         if Data = Truetype.No_Data then
            Smallest_Covering (V, Faces, Code, Read_Face, Pick);
            if Pick /= 0 then
               Load (V, Faces, Pick, Font, Data, Ok);
               if Ok then
                  Face := Pick;
               end if;
            end if;
         end if;
         if Data /= Truetype.No_Data then
            Fallback.Add (Font);
         end if;
      end if;
      --  Last, the interface face (for the Latin a Korean face lacks).
      Fallback.Add (Interface_Font);

      --  A face loaded before and no longer needed.
      if Data /= Truetype.No_Data
        and then (Truetype.Glyph_Index (Reading, Code) /= 0
                  or else Truetype.Glyph_Index (Interface_Font, Code) /= 0)
      then
         Glyph_Cache.Drop;
         Font_Buffers.Release (Data);
         Face := 0;
      end if;
   end Choose_Fallback;

   procedure Free (Data : in out Truetype.Data_Ref) is
   begin
      Font_Buffers.Release (Data);
   end Free;

end Font_Loader;
