with Card_Model;
with Image_Blocks;

package body Card_IO with SPARK_Mode => Off is
   package M renames Card_Model;
   procedure Power_Cycle is
   begin
      M.Cycles := M.Cycles + 1;
   end Power_Cycle;
   procedure Start (Capacity : out Unsigned_64; OK : out Boolean) is
   begin
      M.Attempts := M.Attempts + 1;
      OK := M.Attempts = M.Succeed_On;
      Capacity := (if OK then M.Capacity else 0);
   end Start;
   procedure Read_Blocks
     (LBA : Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean) is
   begin
      M.Reads := M.Reads + 1;
      OK := not M.Fail_Read;
      if OK and M.Use_Image then
         Image_Blocks.Read_Blocks (LBA, Data, OK);
      else
         for I in Data'Range loop
            Data (I) := (if OK then Bytes.Byte ((Unsigned_64 (LBA) * 512 +
                          Unsigned_64 (I - Data'First)) mod 251) else 0);
         end loop;
      end if;
      if not OK then
         for I in Data'Range loop
            Data (I) := 0;
         end loop;
      end if;
   end Read_Blocks;
   procedure Log_Status is
   begin
      null;
   end Log_Status;
end Card_IO;
