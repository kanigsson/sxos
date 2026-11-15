with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Book_Source;
with Bytes;
with Cache_Test_Fonts;
with Fat32;
with Hyphen_Loader;
with Interfaces;
with Reader;
with Image_Blocks;
with Image_Books;
with Image_FS;
with Image_Reader;
with Mono_Frame;
with Truetype;

--  Self-contained reader sessions using generated FAT/EPUB fixtures and a
--  synthetic font. No device, installed font, or external image tools needed.
procedure Reader_States_Check is
   use type Image_FS.Mount_Status;
   use type Image_Books.Status;
   use type Image_Reader.Position;
   V : Image_FS.Volume;
   Mounted : Image_FS.Mount_Status;
   Result : Image_Books.Status;
   F : Truetype.Font;
   OK, Moved : Boolean;
   Fr : Mono_Frame.Frame;
   Masks : Mono_Frame.Grey_Masks;

   Reads : Natural := 0;
   Fail_After : Natural := Natural'Last;
   procedure Fault_Read
     (LBA : Interfaces.Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean) is
   begin
      if Reads >= Fail_After then
         Data := (others => 0);
         OK := False;
      else
         Reads := Reads + 1;
         Image_Blocks.Read_Blocks (LBA, Data, OK);
      end if;
   end Fault_Read;
   package Fault_FS is new Fat32 (Fault_Read);
   package Fault_Books is new Book_Source (Fault_FS, "Books");
   package Fault_Hyphens is new Hyphen_Loader (Fault_FS, "Hyphenation");
   package Fault_Reader is new Reader (Fault_FS, Fault_Books, Fault_Hyphens);

   procedure Recovery is
      use type Fault_FS.Mount_Status;
      use type Fault_Books.Status;
      FV : Fault_FS.Volume;
      FM : Fault_FS.Mount_Status;
      Fault_Result : Fault_Books.Status;
      Saw_Reload_Failure : Boolean := False;
   begin
      Fault_FS.Mount (FV, FM);
      pragma Assert (FM = Fault_FS.OK);
      for Cut in 0 .. 30 loop
         Fail_After := Natural'Last;
         Fault_Reader.Open
           (FV, "empty-last.epub", F, 24, (1, Positive'Last), Fault_Result);
         pragma Assert (Fault_Result = Fault_Books.OK and then Fault_Reader.Page > 1);
         Reads := 0;
         Fail_After := Cut;
         Fault_Reader.Next_Page (FV, Moved);
         if not Moved and then Fault_Reader.Page_Count = 0 then
            Saw_Reload_Failure := True;
            pragma Assert (Fault_Reader.Chapter = 1 and then Fault_Reader.Page = 1);
            Fault_Reader.Draw (FV, Fr, Masks, False, F, "Failed reload", (others => <>));
         end if;
         Fail_After := Natural'Last;
         Fault_Reader.Close;
      end loop;
      pragma Assert (Saw_Reload_Failure);
      Put_Line ("reader states: failed reload safely resets the selected page");
   end Recovery;

   procedure Open (Name : String; Size : Positive := 24;
                   At_Pos : Image_Reader.Position := (others => <>)) is
   begin
      Image_Reader.Open (V, Name, F, Size, At_Pos, Result);
      pragma Assert (Result = Image_Books.OK and then Image_Reader.Is_Open);
      pragma Assert (Image_Reader.Chapter > 0);
   end Open;

   procedure Draw is
   begin
      Image_Reader.Draw (V, Fr, Masks, False, F, "Fixture", (others => <>));
      Image_Reader.Draw (V, Fr, Masks, True, F, "Fixture", (others => <>));
      Image_Reader.Draw (V, Fr, Masks, True, F, "Fixture", (others => <>), Menu => True);
   end Draw;

   procedure Walk (Name : String) is
      First, Last : Image_Reader.Position;
      Forward : Positive := 1;
      Backward : Positive := 1;
   begin
      Open (Name);
      First := Image_Reader.Where;
      Image_Reader.Prev_Page (V, Moved);
      pragma Assert (not Moved and then Image_Reader.Where = First);
      loop
         Last := Image_Reader.Where;
         Image_Reader.Next_Page (V, Moved);
         exit when not Moved;
         pragma Assert (Image_Reader.Where /= Last);
         Forward := Forward + 1;
         pragma Assert (Forward < 1000);
      end loop;
      pragma Assert (Image_Reader.Where = Last);
      Draw;
      Open (Name, At_Pos => Last);
      pragma Assert (Image_Reader.Where = Last);
      loop
         Image_Reader.Prev_Page (V, Moved);
         exit when not Moved;
         Backward := Backward + 1;
         pragma Assert (Backward <= Forward);
      end loop;
      pragma Assert (Forward = Backward and then Image_Reader.Where = First);
      Put_Line (Name & ": walked" & Forward'Image & " pages both ways");
   end Walk;
begin
   Image_Blocks.Open (Ada.Command_Line.Argument (1));
   Image_FS.Mount (V, Mounted);
   pragma Assert (Mounted = Image_FS.OK);
   Truetype.Open (Cache_Test_Fonts.Rectangle (600, 700), F, OK);
   pragma Assert (OK);
   Walk ("nested.epub");
   Walk ("empty-first.epub");
   Walk ("empty-last.epub");
   Open ("empty-last.epub");
   pragma Assert (Image_Reader.Page_Count > 1);
   Walk ("all-empty.epub");
   Walk ("cp1252.txt");
   Open ("nested.epub");
   Image_Reader.Load_Contents (V);
   pragma Assert (Image_Reader.Contents_Count = 2);
   for I in 1 .. Image_Reader.Contents_Count loop
      Image_Reader.Go_To_Entry (V, I, Moved);
      pragma Assert (Moved and then Image_Reader.Chapter = I);
      pragma Assert (Image_Reader.Contents_Here = I);
      Image_Reader.Draw_Contents (Fr, F, "Contents", I, I, (others => <>));
   end loop;
   Open ("all-empty.epub");
   pragma Assert (Image_Reader.Page_Count = 0 and then Image_Reader.Page = 1);
   Image_Reader.Load_Contents (V);
   Image_Reader.Go_To_Entry (V, 2, Moved);
   pragma Assert (not Moved and then Image_Reader.Chapter = 1);
   Draw;
   Open ("longpath.epub");
   pragma Assert (Image_Reader.Page_Count = 0);
   Draw;
   Image_Reader.Next_Page (V, Moved);
   pragma Assert (Moved and then Image_Reader.Chapter = 2);
   Open ("longlang.epub");
   pragma Assert (Image_Reader.Language'Length <= 35);
   Open ("cp1252.txt", Positive'Last);
   Draw;
   Image_Reader.Open (V, "absent.txt", F, 24, (others => <>), Result);
   pragma Assert (Result /= Image_Books.OK and then not Image_Reader.Is_Open);
   pragma Assert (Image_Reader.Chapter = 0 and then Image_Reader.Page_Count = 0);
   Open ("cp1252.txt");
   Image_Reader.Close;
   Image_Reader.Close;
   pragma Assert (not Image_Reader.Is_Open);
   Recovery;
   Put_Line ("reader states: passed");
end Reader_States_Check;
