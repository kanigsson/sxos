with Bytes;

package body Inflate_Files with SPARK_Mode => On is
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;

   procedure Read_Exact
     (V : in out FS.Volume; F : in out FS.File;
      Offset : Interfaces.Unsigned_32;
      Into : in out Inflate.Byte_Array; Result : out Read_Status)
   is
      Chunk : Bytes.Byte_Array (0 .. 511) with Relaxed_Initialization;
      Pos : Natural := 0;
      Count : Natural;
      Read_Ok : Boolean;
   begin
      if Interfaces.Unsigned_64 (Offset) + Interfaces.Unsigned_64 (Into'Length)
        > Interfaces.Unsigned_64 (FS.Size (F))
      then
         Result := Short_Read;
         return;
      end if;
      while Pos < Into'Length loop
         pragma Loop_Invariant (Pos <= Into'Length);
         pragma Loop_Invariant
           (Interfaces.Unsigned_64 (Offset) + Interfaces.Unsigned_64 (Pos)
            <= Interfaces.Unsigned_64 (Interfaces.Unsigned_32'Last));
         declare
            --  Stop the first chunk at the sector boundary. ZIP members
            --  usually start unaligned; fixed 512-byte chunks would read
            --  each intervening sector twice.
            Block_Left : constant Positive := Chunk'Length - Natural
              ((Offset + Interfaces.Unsigned_32 (Pos)) mod Chunk'Length);
            Want : constant Positive := Positive'Min (Block_Left, Into'Length - Pos);
         begin
            FS.Read (V, F, Offset + Interfaces.Unsigned_32 (Pos),
                     Chunk (0 .. Want - 1), Count, Read_Ok);
            if not Read_Ok or else Count /= Want then
               Result := (if Read_Ok then Short_Read else Read_Error);
               return;
            end if;
            for I in 0 .. Want - 1 loop
               Into (Into'First + Pos + I) := Inflate.Byte (Chunk (I));
            end loop;
            Pos := Pos + Want;
         end;
      end loop;
      Result := OK;
   end Read_Exact;
end Inflate_Files;
