with Interfaces;

with Font_Buffers;
with Fat32;
with Font_Catalog;
with Truetype;

--  Read a face from /Fonts into owned, immutable storage and parse it.
--  Free releases the storage and invalidates every copy of its handle.
generic
   with package FS is new Fat32 (<>);
   Fonts_Folder : String;
package Font_Loader with SPARK_Mode => On is

   --  Data is the font's buffer handle (No_Data when Ok is False: nothing is kept).
   --  A face with no free block of the heap large enough is not loaded
   --  (Ok is False), as a file that does not read.
   procedure Load
     (V     : in out FS.Volume;
      Faces : Font_Catalog.List;
      Face  : Font_Catalog.Index;
      Font  : out Truetype.Font;
      Data  : out Truetype.Data_Ref;
      Ok    : out Boolean)
     with Pre => Face <= Faces.Count,
          Post => (if Ok then Font_Buffers.Valid (Data)
                   else Font_Buffers."=" (Data, Truetype.No_Data));

   --  For a face that is never replaced.
   procedure Load
     (V     : in out FS.Volume;
      Faces : Font_Catalog.List;
      Face  : Font_Catalog.Index;
      Font  : out Truetype.Font;
      Ok    : out Boolean)
     with Pre => Face <= Faces.Count;

   --  Whether Face has a glyph for Code, from its table directory and cmap
   --  alone: the rest of the file is not read.
   procedure Covers
     (V      : in out FS.Volume;
      Faces  : Font_Catalog.List;
      Face   : Font_Catalog.Index;
      Code   : Interfaces.Unsigned_32;
      Result : out Boolean)
     with Pre => Face <= Faces.Count;

   --  The smallest file of Faces, other than Except, that Covers Code; 0
   --  when there is none.  For the fallback face, which is read whole.
   procedure Smallest_Covering
     (V      : in out FS.Volume;
      Faces  : Font_Catalog.List;
      Code   : Interfaces.Unsigned_32;
      Except : Font_Catalog.Count_Type;
      Face   : out Font_Catalog.Count_Type)
     with Post => Face <= Faces.Count;

   --  Set the Fallback chain: a face with a glyph for Code (Reading, else
   --  Interface_Font, when that has one; else the smallest other face in
   --  /Fonts that has, loaded whole into Font and Data, Face its index),
   --  then Interface_Font.  A face loaded so is kept while later calls
   --  still need it and freed when they do not; Face is 0 and Data No_Data
   --  when none is loaded.  Read_Face is the reading face's index (it is
   --  not probed again).
   procedure Choose_Fallback
     (V         : in out FS.Volume;
      Faces     : Font_Catalog.List;
      Code      : Interfaces.Unsigned_32;
      Interface_Font, Reading : Truetype.Font;
      Read_Face : Font_Catalog.Count_Type;
      Font      : in out Truetype.Font;
      Data      : in out Truetype.Data_Ref;
      Face      : in out Font_Catalog.Count_Type)
     with Pre => Face <= Faces.Count, Post => Face <= Faces.Count;

   --  Release a buffer from Load; old handles cannot read released storage.
   procedure Free (Data : in out Truetype.Data_Ref)
     with Post => Font_Buffers."=" (Data, Truetype.No_Data);

end Font_Loader;
