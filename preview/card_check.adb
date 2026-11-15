with Ada.Command_Line;
with Ada.Directories;
with Ada.Text_IO; use Ada.Text_IO;
with Bytes;
with Card;
with Card_Books;
with Card_Model;
with Card_Reader;
with Cache_Test_Fonts;
with Truetype;
with Mono_Frame;
with Image_Blocks;
with Interfaces; use Interfaces;

procedure Card_Check is
   package M renames Card_Model;
   use type Bytes.Byte;
   use type Card.FS.Mount_Status;
   use type Card_Books.Status;
   OK : Boolean;
   Block : Bytes.Byte_Array (0 .. 511) := (others => 77);

   procedure Initialize (At_Attempt : Natural; Expect : Boolean) is
   begin
      M.Attempts := 0;
      M.Cycles := 0;
      M.Reads := 0;
      M.Succeed_On := At_Attempt;
      Card.Initialize (OK);
      pragma Assert (OK = Expect);
      pragma Assert (M.Attempts = (if Expect then At_Attempt else 4));
      pragma Assert (M.Cycles = M.Attempts);
   end Initialize;

   procedure Reject (LBA : Unsigned_32; Len : Natural) is
      Buf : Bytes.Byte_Array (9 .. 9 + Len - 1) := (others => 77);
      Before : constant Natural := M.Reads;
   begin
      Card.Read_Blocks (LBA, Buf, OK);
      pragma Assert (not OK and then M.Reads = Before);
      pragma Assert (for all B of Buf => B = 0);
   end Reject;
begin
   Card.Read_Blocks (0, Block, OK);
   pragma Assert (not OK and then M.Reads = 0);
   pragma Assert (for all B of Block => B = 0);
   for Attempt in 0 .. 5 loop
      Initialize (Attempt, Attempt in 1 .. 4);
   end loop;
   Reject (0, 512); -- last initialization exhausted its retries
   Initialize (1, True);
   Reject (0, 0);
   Reject (0, 511);
   Reject (0, 513);
   Reject (16, 512);
   Reject (15, 1024);
   Reject (Unsigned_32'Last, 512);
   Card.Read_Blocks (15, Block, OK);
   pragma Assert (OK);
   for I in Block'Range loop
      pragma Assert (Block (I) = Bytes.Byte ((15 * 512 + I) mod 251));
   end loop;
   M.Fail_Read := True;
   Card.Read_Blocks (0, Block, OK);
   pragma Assert (not OK and then (for all B of Block => B = 0));
   M.Fail_Read := False;

   M.Capacity := 2**32;
   Initialize (1, True);
   declare
      High : Bytes.Byte_Array (Natural'Last - 511 .. Natural'Last);
   begin
      Card.Read_Blocks (Unsigned_32'Last, High, OK);
      pragma Assert (OK);
      for I in High'Range loop
         pragma Assert (High (I) = Bytes.Byte ((Unsigned_64 (Unsigned_32'Last) * 512 +
           Unsigned_64 (I - High'First)) mod 251));
      end loop;
   end;
   Reject (Unsigned_32'Last, 1024);

   --  Run the firmware's concrete FS and Book_Source instances on a FAT image.
   declare
      V : Card.FS.Volume;
      Mounted : Card.FS.Mount_Status;
      B : Card_Books.Book;
      Result : Card_Books.Status;
      Path : constant String := Ada.Command_Line.Argument (1);
      Font : Truetype.Font;
      Frame : Mono_Frame.Frame;
      Masks : Mono_Frame.Grey_Masks;
      Loaded, Moved : Boolean;
   begin
      Image_Blocks.Open (Path);
      M.Use_Image := True;
      M.Capacity := Unsigned_64 (Ada.Directories.Size (Path)) / 512;
      Initialize (1, True);
      Card.FS.Mount (V, Mounted);
      pragma Assert (Mounted = Card.FS.OK);
      Card_Books.Open (V, "stored.epub", B, Result);
      pragma Assert (Result = Card_Books.OK and then Card_Books.Chapter_Count (B) = 2);
      Card_Books.Load (V, B, 1, Result);
      pragma Assert (Result = Card_Books.OK and then Card_Books.Text_Last (B) > 0);
      Card_Books.Close (B);
      Truetype.Open (Cache_Test_Fonts.Rectangle (600, 700), Font, Loaded);
      pragma Assert (Loaded);
      Card_Reader.Open (V, "stored.epub", Font, 24, (others => <>), Result);
      pragma Assert (Result = Card_Books.OK and then Card_Reader.Is_Open);
      Card_Reader.Load_Contents (V);
      pragma Assert (Card_Reader.Contents_Count = 2);
      Card_Reader.Go_To_Entry (V, 2, Moved);
      pragma Assert (Moved and then Card_Reader.Where.Chapter = 2);
      Card_Reader.Draw (V, Frame, Masks, True, Font, "Firmware reader", (others => <>));
      Card_Reader.Close;
   end;
   Put_Line ("card: retries, range/alignment, high indices, failures and firmware FS/book/reader instances passed");
end Card_Check;
