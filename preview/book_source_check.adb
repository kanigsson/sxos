with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Book_Source;
with Bytes;
with Fat32;
with Image_Blocks;
with Image_Books;
with Image_FS;
with Interfaces;
with Toc;

procedure Book_Source_Check is
   use type Image_Books.Status;
   use type Image_FS.Mount_Status;
   V : Image_FS.Volume;
   B : Image_Books.Book;
   Result : Image_Books.Status;
   Mounted : Image_FS.Mount_Status;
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

   procedure Open (Name : String; Expected : Image_Books.Status := Image_Books.OK) is
   begin
      Image_Books.Open (V, Name, B, Result);
      pragma Assert (Result = Expected);
      pragma Assert ((Image_Books.Chapter_Count (B) > 0) = (Result = Image_Books.OK));
      pragma Assert (Image_Books.Text_Last (B) = 0 and then Image_Books.Contents_Count (B) = 0);
   end Open;

   procedure Long_Section (I : Positive) is
      Expected : constant Character := Character'Val (65 + (I - 1) mod 26);
   begin
      Image_Books.Load (V, B, I, Result);
      pragma Assert (Result = Image_Books.OK);
      pragma Assert (Image_Books.Text_Last (B) = (if I = 40 then 65536 else 65537));
      declare
         View : constant access constant String := Image_Books.Text (B);
      begin
         for K in 1 .. 65536 loop
            pragma Assert (View (K) = Expected);
         end loop;
         if I < 40 then
            pragma Assert (View (65537) = ASCII.LF);
         end if;
      end;
   end Long_Section;

   procedure Label (I : Positive; Expected : String; Level : Toc.Level_Type := 1) is
      Line : constant Toc.Line := Image_Books.Contents_Lines (B) (I);
   begin
      pragma Assert (Line.Level = Level);
      pragma Assert (Image_Books.Contents_Labels (B) (Line.First .. Line.Last) = Expected);
      pragma Assert (Image_Books.Contents_Target (B, I).Chapter = I);
   end Label;

   procedure Contents (Name, First, Second : String; Nested : Boolean := False) is
   begin
      Open (Name);
      pragma Assert (Image_Books.Has_Contents (B));
      Image_Books.Load (V, B, 1, Result);
      pragma Assert (Result = Image_Books.OK);
      Image_Books.Load_Contents (V, B);
      pragma Assert (Image_Books.Contents_Count (B) = 2);
      Label (1, First);
      Label (2, Second, (if Nested then 2 else 1));
      Image_Books.Load_Contents (V, B); -- cached, with current chapter retained
      pragma Assert (Image_Books.Text (B) (1 .. Image_Books.Text_Last (B)) = "Alpha βeta");
   end Contents;
begin
   Image_Blocks.Open (Ada.Command_Line.Argument (1) & "/book-states.img");
   Image_FS.Mount (V, Mounted);
   pragma Assert (Mounted = Image_FS.OK);
   Open ("long.txt");
   pragma Assert (Image_Books.Chapter_Count (B) = 40 and then not Image_Books.Has_Contents (B));
   for I in 1 .. 40 loop
      Long_Section (I);
   end loop;
   Long_Section (31);
   Long_Section (32);
   Long_Section (1);
   Long_Section (40);
   Open ("empty.txt", Image_Books.Not_A_Book);
   Open ("spaces.txt", Image_Books.Not_A_Book);
   Open ("absent.txt", Image_Books.Not_Found);
   Open ("missing.epub", Image_Books.Not_A_Book);
   Open ("no-spine.epub", Image_Books.Not_A_Book);
   Open ("cp1252.txt");
   Image_Books.Load (V, B, 1, Result);
   pragma Assert (Result = Image_Books.OK);
   pragma Assert (Image_Books.Text (B) (1 .. Image_Books.Text_Last (B)) = "A€ B“ C”");
   declare
      Long_Name : constant String (1 .. Image_Books.Max_Path + 1) := (others => 'x');
      Shifted : constant String (Positive'Last - 9 .. Positive'Last) := "cp1252.txt";
   begin
      Open (Long_Name, Image_Books.Too_Big);
      Open (Shifted);
   end;
   Contents ("fallback.epub", "Chapter 1", "Chapter 2");
   Contents ("unknown.epub", "Chapter 1", "Chapter 2");
   Contents ("ncx.epub", "Chapter 1", "Second");
   Contents ("nested.epub", "First part", "Second", Nested => True);
   Open ("many.epub");
   Image_Books.Load_Contents (V, B);
   pragma Assert (Image_Books.Contents_Count (B) = 1234);
   for I in 1 .. 1234 loop
      Label (I, "Chapter" & Positive'Image (I));
   end loop;
   Open ("longpath.epub");
   Image_Books.Load (V, B, 1, Result);
   pragma Assert (Result = Image_Books.Not_Found and then Image_Books.Text_Last (B) = 0);
   Image_Books.Load (V, B, 2, Result);
   pragma Assert (Result = Image_Books.OK and then Image_Books.Text_Last (B) = 2199);
   Image_Books.Close (B);
   Image_Books.Close (B);
   declare
      use type Fault_FS.Mount_Status;
      use type Fault_Books.Status;
      FV : Fault_FS.Volume;
      FB : Fault_Books.Book;
      FM : Fault_FS.Mount_Status;
      FR : Fault_Books.Status;
      Saw_Read_Error : Boolean := False;
   begin
      for N in 0 .. 8 loop
         Fail_After := Natural'Last;
         Fault_FS.Mount (FV, FM);
         pragma Assert (FM = Fault_FS.OK);
         Reads := 0;
         Fail_After := N;
         Fault_Books.Open (FV, "long.txt", FB, FR);
         pragma Assert (FR = Fault_Books.Not_Found or else FR = Fault_Books.Read_Error);
         Saw_Read_Error := Saw_Read_Error or else FR = Fault_Books.Read_Error;
         pragma Assert (Fault_Books.Chapter_Count (FB) = 0
                        and then Fault_Books.Text_Last (FB) = 0);
      end loop;
      pragma Assert (Saw_Read_Error);
      Fail_After := Natural'Last;
      Fault_Books.Open (FV, "cp1252.txt", FB, FR);
      pragma Assert (FR = Fault_Books.OK);
      Fault_Books.Load (FV, FB, 1, FR);
      pragma Assert (FR = Fault_Books.OK);
      pragma Assert (Fault_Books.Text (FB) (1 .. Fault_Books.Text_Last (FB)) = "A€ B“ C”");
      Fault_Books.Close (FB);
   end;
   Put_Line ("book source: growing sections, reuse, empty/invalid books, encodings and TOC fallbacks passed");
end Book_Source_Check;
