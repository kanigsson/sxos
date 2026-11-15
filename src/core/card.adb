with Card_IO;

package body Card
  with SPARK_Mode => On, Refined_State => (State => (Ready, Capacity))
is
   use type Interfaces.Unsigned_64;
   Ready : Boolean := False;
   Capacity : Interfaces.Unsigned_64 := 0;

   procedure Read_Blocks
     (LBA : Interfaces.Unsigned_32; Data : out Bytes.Byte_Array; Ok : out Boolean)
   is
      Len : constant Interfaces.Unsigned_64 := Interfaces.Unsigned_64'(Data'Length);
   begin
      if not Ready or else Len = 0 or else Len > Interfaces.Unsigned_64 (Natural'Last)
        or else Len mod 512 /= 0
        or else Interfaces.Unsigned_64 (LBA) + Len / 512 > Capacity
      then
         for I in Data'Range loop
            Data (I) := 0;
         end loop;
         Ok := False;
         return;
      end if;
      Card_IO.Read_Blocks (LBA, Data, Ok);
   end Read_Blocks;

   procedure Initialize (Ok : out Boolean) is
   begin
      for Attempt in 1 .. 4 loop
         Card_IO.Power_Cycle;
         Card_IO.Start (Capacity, Ready);
         exit when Ready;
      end loop;
      Card_IO.Log_Status;
      Ok := Ready;
   end Initialize;
end Card;
