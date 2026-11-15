with Ada.Unchecked_Deallocation;
with Deflate;
with Inflate;
with Inflate.CRC32;
with Inflate_Files;
with Interfaces; use Interfaces;
with Zip;

package body Zip_Archives with SPARK_Mode => On is
   procedure Free is new Ada.Unchecked_Deallocation
     (Bytes.Byte_Array, Bytes.Byte_Array_Access);
   procedure Free is new Ada.Unchecked_Deallocation (String, String_Access);
   type Inflate_Access is access Inflate.Byte_Array;
   procedure Free is new Ada.Unchecked_Deallocation
     (Inflate.Byte_Array, Inflate_Access);
   package Decoder_Input is new Inflate_Files (FS);

   procedure Release_Text (A : in out Archive) is
   begin
      Free (A.Member);
   end Release_Text;

   procedure Take_Text (A : in out Archive; Into : in out String_Access) is
   begin
      Into := A.Member;
      A.Member := null;
   end Take_Text;

   procedure Close (A : in out Archive) is
   begin
      Free (A.Member);
      Free (A.Directory);
   end Close;

   --  Keep every destination byte initialized even when a device read
   --  fails. Reads stop at sector boundaries, including an unaligned start.
   procedure Read_Exact
     (V : in out FS.Volume; F : in out FS.File; Offset : Unsigned_32;
      Into : in out Bytes.Byte_Array; Result : out Status)
     with Pre => Into'Last < Natural'Last
   is
      Chunk : Bytes.Byte_Array (0 .. 511) with Relaxed_Initialization;
      Pos : Natural := 0;
      Count : Natural;
      Read_Ok : Boolean;
   begin
      if Unsigned_64 (Offset) + Unsigned_64 (Into'Length)
        > Unsigned_64 (FS.Size (F))
      then
         Result := Not_An_Archive;
         return;
      end if;
      while Pos < Into'Length loop
         pragma Loop_Invariant (Pos <= Into'Length);
         pragma Loop_Invariant
           (Unsigned_64 (Offset) + Unsigned_64 (Pos) <= Unsigned_64 (Unsigned_32'Last));
         declare
            Block_Left : constant Positive := Chunk'Length - Natural
              ((Offset + Unsigned_32 (Pos)) mod Chunk'Length);
            Want : constant Positive := Positive'Min (Block_Left, Into'Length - Pos);
         begin
            FS.Read (V, F, Offset + Unsigned_32 (Pos),
                     Chunk (0 .. Want - 1), Count, Read_Ok);
            if not Read_Ok or else Count /= Want then
               Result := (if Read_Ok then Not_An_Archive else Read_Error);
               return;
            end if;
            for I in 0 .. Want - 1 loop
               Into (Into'First + Pos + I) := Chunk (I);
            end loop;
            Pos := Pos + Want;
         end;
      end loop;
      Result := OK;
   end Read_Exact;

   procedure Open
     (V : in out FS.Volume; F : FS.File; A : in out Archive; Result : out Status)
   is
      Size : constant Unsigned_32 := FS.Size (F);
      Tail_Length : constant Natural := Natural (Unsigned_32'Min (Size, Zip.Tail_Size));
      Tail : Bytes.Byte_Array_Access;
      Dir : Zip.Directory;
      Found : Boolean;
   begin
      Close (A);
      A.File := F;
      if Tail_Length < 22 then
         Result := Not_An_Archive;
         return;
      end if;
      Tail := new Bytes.Byte_Array (0 .. Tail_Length - 1);
      Read_Exact (V, A.File, Size - Unsigned_32 (Tail_Length), Tail.all, Result);
      if Result /= OK then
         Free (Tail);
         return;
      end if;
      Zip.Find_Directory (Tail.all, Size, Dir, Found);
      Free (Tail);
      if not Found or else Dir.Size = 0 then
         Result := Not_An_Archive;
         return;
      elsif Dir.Size > Max_Directory then
         Result := Too_Big;
         return;
      end if;
      A.Directory := new Bytes.Byte_Array (0 .. Natural (Dir.Size) - 1);
      Read_Exact (V, A.File, Dir.Offset, A.Directory.all, Result);
      if Result /= OK then
         Free (A.Directory);
      end if;
   end Open;

   procedure Read_Exact
     (V : in out FS.Volume; F : in out FS.File; Offset : Unsigned_32;
      Into : in out Inflate.Byte_Array; Result : out Status)
   is
      R : Decoder_Input.Read_Status;
   begin
      Decoder_Input.Read_Exact (V, F, Offset, Into, R);
      Result := (case R is
                   when Decoder_Input.OK => OK,
                   when Decoder_Input.Short_Read => Not_An_Archive,
                   when Decoder_Input.Read_Error => Read_Error);
   end Read_Exact;

   procedure Extract
     (V : in out FS.Volume; A : in out Archive; Path : String;
      Result : out Status)
   is
      M : Zip.Member;
      Found : Boolean;
      Header : Bytes.Byte_Array (0 .. Zip.Local_Header_Size - 1);
      Start : Unsigned_32;
      Size, Packed : Natural;
      Decoded, Compressed : Inflate_Access;
      Valid : Boolean;
   begin
      Release_Text (A);
      Zip.Find (A.Directory.all, Path, M, Found);
      if not Found then
         Result := Not_Found;
         return;
      elsif M.Method /= Zip.Stored and then M.Method /= Zip.Deflated then
         Result := Unsupported;
         return;
      elsif M.Size > Max_Member or else M.Compressed > Max_Member then
         Result := Too_Big;
         return;
      elsif M.Method = Zip.Stored and then M.Compressed /= M.Size then
         Result := Bad_Data;
         return;
      end if;
      Size := Natural (M.Size);
      Packed := Natural (M.Compressed);
      Read_Exact (V, A.File, M.Header_Offset, Header, Result);
      if Result /= OK then
         return;
      end if;
      Zip.Data_Offset (Header, M, Start, Found);
      if not Found then
         Result := Not_An_Archive;
         return;
      end if;
      Decoded := new Inflate.Byte_Array'(1 .. Size => 0);
      if M.Method = Zip.Stored then
         Read_Exact (V, A.File, Start, Decoded.all, Result);
      elsif Packed = 0 then
         Result := Bad_Data;
      else
         Compressed := new Inflate.Byte_Array'(1 .. Packed => 0);
         Read_Exact (V, A.File, Start, Compressed.all, Result);
         if Result = OK then
            Deflate.Decode (Compressed.all, Decoded.all, Valid);
            if not Valid then
               Result := Bad_Data;
            end if;
         end if;
         Free (Compressed);
      end if;
      if Result = OK and then Unsigned_32 (Inflate.CRC32.Compute (Decoded.all)) /= M.CRC then
         Result := Bad_Data;
      end if;
      if Result = OK then
         --  Compressed storage has already been freed. The byte-to-text
         --  copy needs only the decoded bytes and the new heap String.
         A.Member := new String'(1 .. Size => Character'Val (0));
         for I in 1 .. Size loop
            A.Member (I) := Character'Val (Decoded (I));
         end loop;
      end if;
      Free (Decoded);
   end Extract;
end Zip_Archives;
