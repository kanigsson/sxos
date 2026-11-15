--  Run after: python3 preview/make_book_fixture.py FIXTURE_DIRECTORY
with Ada.Command_Line; use Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Text_IO; use Ada.Text_IO;
with Bytes;
with Deflate;
with Fat32;
with Image_Blocks;
with Image_Books;
with Image_FS;
with Inflate;
with Inflate_Files;
with Interfaces;
with Xhtml_Text;

procedure Archive_Check is
   Root : constant String := Argument (1);
   use type Inflate.Byte;
   use type Interfaces.Unsigned_32;
   use type Image_Books.Status;
   use type Image_FS.Mount_Status;

   function Read_Vector (Name : String) return Inflate.Byte_Array is
      use Ada.Streams;
      Size : constant Natural := Natural (Ada.Directories.Size (Root & "/" & Name));
      Raw : Stream_Element_Array (1 .. Stream_Element_Offset (Size));
      Last : Stream_Element_Offset;
      F : Stream_IO.File_Type;
      Result : Inflate.Byte_Array (7 .. Size + 6);
   begin
      Stream_IO.Open (F, Stream_IO.In_File, Root & "/" & Name);
      Stream_IO.Read (F, Raw, Last);
      Stream_IO.Close (F);
      pragma Assert (Last = Raw'Last);
      for I in 0 .. Size - 1 loop
         Result (7 + I) := Inflate.Byte (Raw (Stream_Element_Offset (I + 1)));
      end loop;
      return Result;
   end Read_Vector;

   Expected : constant Inflate.Byte_Array := Read_Vector ("plain.bin");
   Ok : Boolean;
   V : Image_FS.Volume;
   Mount_Status : Image_FS.Mount_Status;
   Book : Image_Books.Book;
   Status : Image_Books.Status;
   Fail_Block : Interfaces.Unsigned_32 := Interfaces.Unsigned_32'Last;
   Data_Reads : Natural := 0;

   procedure Fault_Read
     (LBA : Interfaces.Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean)
   is
   begin
      if LBA >= 4 then
         Data_Reads := Data_Reads + 1;
      end if;
      if LBA = Fail_Block then
         Data := (others => 0);
         OK := False;
      else
         Image_Blocks.Read_Blocks (LBA, Data, OK);
      end if;
   end Fault_Read;
   package Fault_FS is new Fat32 (Fault_Read);
   package Reader is new Inflate_Files (Fault_FS);
   use type Fault_FS.Mount_Status;
   use type Reader.Read_Status;

   procedure Decode (Name : String) is
      Packed : constant Inflate.Byte_Array := Read_Vector (Name & ".def");
      Output : Inflate.Byte_Array (17 .. Expected'Length + 18) := (others => 16#A5#);
      Extra : Inflate.Byte_Array (Packed'First .. Packed'Last + 3) := (others => 16#FF#);
   begin
      Deflate.Decode (Packed, Output (18 .. Output'Last - 1), Ok);
      pragma Assert (Ok);
      for I in 0 .. Expected'Length - 1 loop
         pragma Assert (Output (18 + I) = Expected (Expected'First + I));
      end loop;
      pragma Assert (Output (17) = 16#A5# and then Output (Output'Last) = 16#A5#);
      --  Trailing container bytes are deliberately accepted, as before.
      Extra (Packed'Range) := Packed;
      Deflate.Decode (Extra, Output (18 .. Output'Last - 1), Ok);
      pragma Assert (Ok);
      Deflate.Decode (Packed, Output (18 .. Output'Last - 2), Ok);
      pragma Assert (not Ok); -- output too short
      Deflate.Decode (Packed, Output (18 .. Output'Last), Ok);
      pragma Assert (not Ok); -- valid stream but wrong declared output length
      Deflate.Decode
        (Packed (Packed'First .. Packed'Last - 1), Output (18 .. Output'Last - 1), Ok);
      pragma Assert (not Ok);
   end Decode;

   procedure Check_Chapter_Two is
      Pattern : constant String := "0123456789 ";
   begin
      Image_Books.Load (V, Book, 2, Status);
      pragma Assert (Status = Image_Books.OK and then Image_Books.Text_Last (Book) = 2199);
      for I in 1 .. Image_Books.Text_Last (Book) loop
         pragma Assert (Image_Books.Text (Book) (I) = Pattern ((I - 1) mod 11 + 1));
      end loop;
   end Check_Chapter_Two;

   procedure Check_Book (Name : String; Corrupt : Boolean := False) is
   begin
      Image_Books.Open (V, Name, Book, Status);
      pragma Assert (Status = Image_Books.OK and then Image_Books.Chapter_Count (Book) = 2);
      pragma Assert (Image_Books.Language (Book) = "en");
      Image_Books.Load (V, Book, 1, Status);
      if Corrupt then
         pragma Assert (Status = Image_Books.Bad_Data and then Image_Books.Text_Last (Book) = 0);
      else
         pragma Assert (Status = Image_Books.OK);
         pragma Assert (Image_Books.Text (Book) (1 .. Image_Books.Text_Last (Book)) = "Alpha βeta");
         pragma Assert (Image_Books.Anchor_Offset (Book, Xhtml_Text.Id_Hash ("start")) = 1);
         Image_Books.Load_Contents (V, Book);
         pragma Assert (Image_Books.Contents_Count (Book) = 2);
         pragma Assert (Image_Books.Contents_Target (Book, 1).Chapter = 1
           and then Image_Books.Contents_Target (Book, 1).Has_Anchor);
         pragma Assert (Image_Books.Contents_Target (Book, 2).Chapter = 2);
         --  Loading the TOC uses the member buffer, not the current text.
         pragma Assert (Image_Books.Text (Book) (1 .. Image_Books.Text_Last (Book)) = "Alpha βeta");
      end if;
      Check_Chapter_Two; -- also recovers after a corrupt preceding chapter
      Image_Books.Close (Book);
      pragma Assert (Image_Books.Chapter_Count (Book) = 0);
   end Check_Book;
begin
   Decode ("stored");
   Decode ("fixed");
   Decode ("dynamic");
   declare
      Empty_Stream : constant Inflate.Byte_Array := Read_Vector ("empty.def");
      Empty : Inflate.Byte_Array (1 .. 0);
      Empty_Input : constant Inflate.Byte_Array (1 .. 0) := (others => 0);
      Bad : constant Inflate.Byte_Array (1 .. 1) := (1 => 7); -- reserved BTYPE
   begin
      Deflate.Decode (Empty_Stream, Empty, Ok);
      pragma Assert (Ok);
      Deflate.Decode (Bad, Empty, Ok);
      pragma Assert (not Ok);
      Deflate.Decode (Empty_Input, Empty, Ok);
      pragma Assert (not Ok);
   end;
   Image_Blocks.Open (Root & "/books.img");
   Image_FS.Mount (V, Mount_Status);
   pragma Assert (Mount_Status = Image_FS.OK);
   Check_Book ("stored.epub");
   Check_Book ("deflated.epub");
   Check_Book ("badstore.epub", True);
   Check_Book ("baddef.epub", True);
   Image_Books.Open (V, "plain.txt", Book, Status);
   pragma Assert (Status = Image_Books.OK and then Image_Books.Chapter_Count (Book) = 1);
   Image_Books.Load (V, Book, 1, Status);
   pragma Assert (Status = Image_Books.OK and then Image_Books.Text_Last (Book) = 22);
   Image_Books.Close (Book);

   --  Sector conversion at shifted array bounds and a failure after one
   --  successful sector. Out-of-file and wrapping extents are rejected.
   declare
      FV : Fault_FS.Volume;
      F : Fault_FS.File;
      Mounted : Fault_FS.Mount_Status;
      Result : Reader.Read_Status;
      Data : Inflate.Byte_Array (17 .. 1042) := (others => 16#A5#);
      Expected_File : Bytes.Byte_Array (0 .. 1023);
      Count : Natural;
   begin
      Fault_FS.Mount (FV, Mounted);
      pragma Assert (Mounted = Fault_FS.OK);
      Fault_FS.Open (FV, "Books/stored.epub", F, Ok);
      pragma Assert (Ok);
      Fault_FS.Read (FV, F, 0, Expected_File, Count, Ok);
      pragma Assert (Ok and then Count = Expected_File'Length);
      Reader.Read_Exact (FV, F, 0, Data (18 .. 1041), Result);
      pragma Assert (Result = Reader.OK);
      for I in Expected_File'Range loop
         pragma Assert (Data (18 + I) = Inflate.Byte (Expected_File (I)));
      end loop;
      pragma Assert (Data (17) = 16#A5# and then Data (1042) = 16#A5#);
      Fault_FS.Read (FV, F, 13, Expected_File, Count, Ok);
      pragma Assert (Ok and then Count = Expected_File'Length);
      Data_Reads := 0;
      Reader.Read_Exact (FV, F, 13, Data (18 .. 1041), Result);
      pragma Assert (Result = Reader.OK and then Data_Reads = 3);
      for I in Expected_File'Range loop
         pragma Assert (Data (18 + I) = Inflate.Byte (Expected_File (I)));
      end loop;
      Reader.Read_Exact (FV, F, Fault_FS.Size (F), Data, Result);
      pragma Assert (Result = Reader.Short_Read);
      Reader.Read_Exact (FV, F, Interfaces.Unsigned_32'Last, Data, Result);
      pragma Assert (Result = Reader.Short_Read);
      Fail_Block := 5;
      Reader.Read_Exact (FV, F, 0, Data (18 .. 1041), Result);
      pragma Assert (Result = Reader.Read_Error);
      Fail_Block := Interfaces.Unsigned_32'Last;
   end;
   Put_Line ("archive: stored/fixed/dynamic DEFLATE, bounds, failures, EPUB chapters, CRC, TOC and text passed");
end Archive_Check;
