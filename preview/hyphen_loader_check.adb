with Ada.Unchecked_Deallocation;
with Cache_Test_Fonts;
with Font_Buffers;
with Page_Layout;
with Text_Metrics;
with Truetype;
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces; use Interfaces;
with Bytes;
with Fat32;
with Hyphen_Loader;
with Hyphenation;
with Hyphenation.Storage;

procedure Hyphen_Loader_Check is
   package HS renames Hyphenation.Storage;
   use type HS.Handle;
   Image : Bytes.Byte_Array (0 .. 64 * 512 - 1);
   Fail_Block : Natural := Natural'Last;
   Reads : Natural := 0;
   Dir_Pos : Natural := 3 * 512;
   File_Number : Natural := 0;
   Prefix : constant String (1 .. 511) := (others => ' ');
   Latin : constant String := "a1bc1d1ef";
   --  The first UTF-8 character crosses the loader's 512-byte read boundary.
   Patterns : constant String := Prefix & "αβ1γδεζ" & ASCII.LF & Latin;

   procedure Read_Blocks
     (LBA : Unsigned_32; Data : out Bytes.Byte_Array; Ok : out Boolean)
   is
      Start : constant Natural := Natural (LBA) * 512;
   begin
      Reads := Reads + 1;
      Ok := Natural (LBA) /= Fail_Block
        and then Start + Data'Length <= Image'Length;
      Data := (others => 0);
      if Ok then
         Data := Image (Start .. Start + Data'Length - 1);
      end if;
   end Read_Blocks;
   package FS is new Fat32 (Read_Blocks);
   package Loader is new Hyphen_Loader (FS, "Hyph");
   package Other_Loader is new Hyphen_Loader (FS, "Hyph");
   use type FS.Mount_Status;
   V : FS.Volume;
   Status : FS.Mount_Status;
   H, Old : HS.Handle;
   Ok : Boolean;
   Saved_Reads : Natural;
   En_Entry, Fr_Entry, Huge_Entry, Ignored : Natural;

   procedure Check (Ref : HS.Handle; At_3 : Boolean := True; At_4 : Boolean := False) is
      Word : constant Hyphenation.Code_Array :=
        (Character'Pos ('a'), Character'Pos ('b'), Character'Pos ('c'),
         Character'Pos ('d'), Character'Pos ('e'), Character'Pos ('f'));
      Points : Hyphenation.Break_Array (1 .. Word'Length);
   begin
      HS.Hyphenate (Ref, Word, Points);
      for I in Points'Range loop
         pragma Assert (Points (I) = ((I = 3 and At_3) or (I = 4 and At_4)));
      end loop;
   end Check;

   procedure LE (At_Byte : Natural; Value : Unsigned_32; Size : Positive := 4) is
   begin
      for I in 0 .. Size - 1 loop
         Image (At_Byte + I) := Unsigned_8 (Shift_Right (Value, 8 * I) and 255);
      end loop;
   end LE;

   procedure Add_File
     (Name, Text : String; Cluster : Positive; SFN_At : out Natural)
   is
      Short : String (1 .. 11) := "PATTERN1TXT";
      Sum : Unsigned_8 := 0;
      Slots : constant Positive := (Name'Length + 12) / 13;
      Offsets : constant array (1 .. 13) of Natural :=
        (1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30);
   begin
      File_Number := File_Number + 1;
      Short (8) := Character'Val (Character'Pos ('0') + File_Number);
      for C of Short loop
         Sum := Rotate_Right (Sum, 1) + Character'Pos (C);
      end loop;
      for Part in reverse 1 .. Slots loop
         Image (Dir_Pos) := Unsigned_8 (Part + (if Part = Slots then 64 else 0));
         Image (Dir_Pos + 11) := 16#0F#;
         Image (Dir_Pos + 13) := Sum;
         for J in 1 .. 13 loop
            declare
               K : constant Positive := (Part - 1) * 13 + J;
               C : constant Unsigned_32 :=
                 (if K <= Name'Length then Character'Pos (Name (Name'First + K - 1))
                  elsif K = Name'Length + 1 then 0 else 16#FFFF#);
            begin
               LE (Dir_Pos + Offsets (J), C, 2);
            end;
         end loop;
         Dir_Pos := Dir_Pos + 32;
      end loop;
      SFN_At := Dir_Pos;
      for I in Short'Range loop
         Image (Dir_Pos + I - 1) := Character'Pos (Short (I));
      end loop;
      Image (Dir_Pos + 11) := 16#20#;
      LE (Dir_Pos + 26, Unsigned_32 (Cluster), 2);
      LE (Dir_Pos + 28, Unsigned_32 (Text'Length));
      Dir_Pos := Dir_Pos + 32;
      for I in Text'Range loop
         Image (Cluster * 512 + I - Text'First) := Character'Pos (Text (I));
      end loop;
      for I in 1 .. (Text'Length - 1) / 512 loop
         LE (512 + (Cluster + I - 1) * 4, Unsigned_32 (Cluster + I));
      end loop;
   end Add_File;

   procedure Mount is
   begin
      FS.Mount (V, Status);
      pragma Assert (Status = FS.OK);
   end Mount;

   procedure Missing (Tag : String) is
   begin
      Loader.Release;
      Mount;
      Loader.Select_Language (V, Tag, H);
      pragma Assert (H = HS.No_Patterns);
      Saved_Reads := Reads;
      Loader.Select_Language (V, Tag, H);
      pragma Assert (H = HS.No_Patterns and then Reads = Saved_Reads);
   end Missing;
begin
   --  Multiple simultaneous tries force registry growth. Different right
   --  minima make a wrongly moved/reused slot observable in the result.
   declare
      Handles : array (1 .. 40) of HS.Handle;
   begin
      for I in Handles'Range loop
         HS.Create (Latin, 2, (if I mod 2 = 0 then 2 else 3), Handles (I), Ok);
         pragma Assert (Ok);
      end loop;
      for I in Handles'Range loop
         Check (Handles (I), At_4 => I mod 2 = 0);
      end loop;
      Old := Handles (1);
      HS.Release (Handles (1));
      Check (Old, False, False);
      HS.Create (Latin, 2, 2, Handles (1), Ok);
      pragma Assert (Ok and then Handles (1) /= Old);
      HS.Release (Old);
      Check (Handles (1), At_4 => True);
      for Ref of Handles loop
         HS.Release (Ref);
      end loop;
   end;
   HS.Create (" " & ASCII.LF, 2, 3, H, Ok);
   pragma Assert (not Ok and then H = HS.No_Patterns);

   --  Both layout paths consume the same owned patterns. A retained geometry
   --  becomes safe, unhyphenated layout after its patterns are released.
   declare
      type Metrics_Access is access Text_Metrics.Table;
      type Work_Access is access Page_Layout.Workspace;
      procedure Free is new Ada.Unchecked_Deallocation
        (Text_Metrics.Table, Metrics_Access);
      procedure Free is new Ada.Unchecked_Deallocation
        (Page_Layout.Workspace, Work_Access);
      Metrics : Metrics_Access := new Text_Metrics.Table;
      Work : Work_Access := new Page_Layout.Workspace;
      Font : Truetype.Font;
      Data : Truetype.Data_Ref := Cache_Test_Fonts.Rectangle (64, 128);
      Geo : Page_Layout.Geometry;
      Line : Page_Layout.Line;
      Count : Positive;
      Width : Natural;
   begin
      Truetype.Open (Data, Font, Ok);
      pragma Assert (Ok);
      Text_Metrics.Prepare (Metrics.all, Font, 16);
      Width := Text_Metrics.Advance (Metrics.all, Font, Character'Pos ('A'));
      pragma Assert (Width > 0);
      Geo := Page_Layout.Make (Metrics.all, Font, 4 * Width, 200);
      Geo.Indent := 0;
      HS.Create ("aaa1aaa", 2, 2, H, Ok);
      pragma Assert (Ok);
      Geo.Hyph := H;
      Page_Layout.Break_Line (Metrics.all, Font, Geo, "AAAAAA", 1, Line);
      pragma Assert (Line.Hyphen and then Line.Last = 3);
      Page_Layout.Page_Lines (Metrics.all, Font, Geo, "AAAAAA", 1, Work.all, Count);
      pragma Assert (Work.Lines (1).Hyphen and then Work.Lines (1).Last = 3);
      HS.Release (H);
      Page_Layout.Break_Line (Metrics.all, Font, Geo, "AAAAAA", 1, Line);
      pragma Assert (not Line.Hyphen and then Line.Last = 4);
      Work.Cached := False;
      Page_Layout.Page_Lines (Metrics.all, Font, Geo, "AAAAAA", 1, Work.all, Count);
      for I in 1 .. Count loop
         pragma Assert (not Work.Lines (I).Hyphen);
      end loop;
      Font_Buffers.Release (Data);
      Free (Metrics);
      Free (Work);
   end;

   --  Tiny FAT fixture with long filenames and a two-cluster pattern file.
   Image (0) := 16#EB#;
   LE (11, 512, 2);
   Image (13) := 1;
   LE (14, 1, 2);
   Image (16) := 1;
   LE (32, 64);
   LE (36, 1);
   LE (44, 2);
   Image (510) := 16#55#;
   Image (511) := 16#AA#;
   for I in 0 .. 63 loop
      LE (512 + I * 4, 16#0FFFFFFF#);
   end loop;
   declare
      Name : constant String := "HYPH       ";
   begin
      for I in Name'Range loop
         Image (2 * 512 + I - 1) := Character'Pos (Name (I));
      end loop;
   end;
   Image (2 * 512 + 11) := 16#10#;
   LE (2 * 512 + 26, 3, 2);
   Add_File ("hyph-en-us.pat.txt", Patterns, 4, En_Entry);
   Add_File ("hyph-de-1996.pat.txt", Latin, 6, Ignored);
   Add_File ("hyph-fr.pat.txt", Latin, 7, Fr_Entry);
   Add_File ("hyph-zz.pat.txt", " " & ASCII.LF, 8, Ignored);
   Add_File ("hyph-hu.pat.txt", Latin, 9, Huge_Entry);
   LE (Huge_Entry + 28, 16#FFFFFFFF#);
   Mount;
   Loader.Select_Language (V, "EN_US", H);
   pragma Assert (HS.Valid (H));
   Check (H);
   declare
      Greek : constant Hyphenation.Code_Array :=
        (16#3B1#, 16#3B2#, 16#3B3#, 16#3B4#, 16#3B5#, 16#3B6#);
      Points : Hyphenation.Break_Array (1 .. 6);
   begin
      HS.Hyphenate (H, Greek, Points);
      for I in Points'Range loop
         pragma Assert (Points (I) = (I = 2));
      end loop;
   end;
   Saved_Reads := Reads;
   Old := H;
   Loader.Select_Language (V, "en-us", H);
   pragma Assert (H = Old and then Reads = Saved_Reads);
   Loader.Select_Language (V, "de", H); -- usual variant
   Check (H, At_4 => True);
   Check (Old, False, False);
   Loader.Select_Language (V, "en_AU", H); -- missing variant -> usual variant
   Check (H);
   Loader.Select_Language (V, "fr_CA", H); -- primary language
   Check (H);
   declare
      High_Tag : constant String (Positive'Last - 1 .. Positive'Last) := "fr";
   begin
      Loader.Select_Language (V, High_Tag, H);
      Check (H);
   end;
   Old := H;
   Loader.Select_Language (V, "", H);
   pragma Assert (H = HS.No_Patterns and then not HS.Valid (Old));
   Saved_Reads := Reads;
   Loader.Select_Language (V, "", H);
   pragma Assert (Reads = Saved_Reads);
   Missing ("qq"); -- absent file; repeated lookup is cached
   Missing ("zz"); -- no valid patterns
   Missing ("hu"); -- oversized directory entry
   Fail_Block := 5; -- failure after the first chunk succeeded
   Missing ("en");
   Fail_Block := Natural'Last;
   LE (512 + 4 * 4, 16#0FFFFFFF#); -- premature end of file chain
   Missing ("en");
   LE (512 + 4 * 4, 5);
   LE (Fr_Entry + 28, 0); -- empty file
   Missing ("fr");
   LE (Fr_Entry + 28, Latin'Length);
   Image (Fr_Entry + 11) := 16#10#; -- a directory named like a pattern file
   Missing ("fr");
   Image (Fr_Entry + 11) := 16#20#;
   Loader.Release;
   Loader.Select_Language (V, "en", H);
   Check (H); -- Release forces a fresh successful read after earlier failure
   Other_Loader.Select_Language (V, "de", Old);
   Check (Old, At_4 => True);
   Loader.Release;
   Check (H, False, False);
   Check (Old, At_4 => True); -- another loader instance still owns its trie
   Other_Loader.Release;
   Check (Old, False, False);
   Put_Line ("hyphen loader: growth/reuse, language selection, UTF-8 chunk boundary, stale handles and failures passed");
end Hyphen_Loader_Check;
