package body Int_Flash with SPARK_Mode => On is
   procedure Read
     (Addr : Unsigned_32; Data : out Bytes.Byte_Array; Ok : out Boolean)
   is
      Done : Natural := 0;
      N : Natural;
   begin
      for I in Data'Range loop
         Data (I) := 0;
      end loop;
      Ok := Long_Long_Integer'(Data'Length) <= Long_Long_Integer (Natural'Last) and then Flash_IO.Allowed (Addr, Data'Length);
      if not Ok then
         return;
      end if;
      while Ok and then Done < Data'Length loop
         pragma Loop_Invariant (Done <= Data'Length and then Done mod 4 = 0);
         pragma Loop_Invariant (Flash_IO.Allowed (Addr, Data'Length));
         pragma Loop_Variant (Increases => Done);
         N := Natural'Min (Flash_IO.Chunk, Data'Length - Done);
         Flash_IO.Read
           (Addr + Unsigned_32 (Done),
            Data (Data'First + Done .. Data'First + (Done + (N - 1))), Ok);
         Done := Done + N;
      end loop;
   end Read;

   procedure Program
     (Addr : Unsigned_32; Data : Bytes.Byte_Array; Ok : out Boolean)
   is
      Done : Natural := 0;
      N : Natural;
   begin
      Ok := Long_Long_Integer'(Data'Length) <= Long_Long_Integer (Natural'Last) and then Flash_IO.Allowed (Addr, Data'Length);
      if not Ok then
         return;
      end if;
      while Ok and then Done < Data'Length loop
         pragma Loop_Invariant (Done <= Data'Length and then Done mod 4 = 0);
         pragma Loop_Invariant (Flash_IO.Allowed (Addr, Data'Length));
         pragma Loop_Variant (Increases => Done);
         N := Natural'Min (Flash_IO.Chunk, Data'Length - Done);
         Flash_IO.Program
           (Addr + Unsigned_32 (Done),
            Data (Data'First + Done .. Data'First + (Done + (N - 1))), Ok);
         Done := Done + N;
      end loop;
   end Program;

   procedure Erase (Addr : Unsigned_32; Ok : out Boolean) is
   begin
      Ok := Flash_IO.Allowed (Addr, Sector_Size) and then Addr mod Sector_Size = 0;
      if Ok then
         Flash_IO.Erase (Addr, Ok);
      end if;
   end Erase;

   function Rom_Chip_Size return Unsigned_32 is (Flash_IO.Rom_Chip_Size);
end Int_Flash;
