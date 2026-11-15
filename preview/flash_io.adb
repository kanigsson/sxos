with Flash_Model;

package body Flash_IO with SPARK_Mode => Off is
   package M renames Flash_Model;
   use type Bytes.Byte;
   procedure Begin_Call (Addr : Unsigned_32; Len : Natural; OK : out Boolean) is
   begin
      M.Calls := M.Calls + 1;
      M.Last_Address := Addr;
      M.Last_Length := Len;
      OK := M.Calls /= M.Fail_At;
   end Begin_Call;
   procedure Read (Addr : Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean) is
   begin
      Begin_Call (Addr, Data'Length, OK);
      for I in Data'Range loop
         Data (I) := (if OK then M.Storage (Natural (Addr) + (I - Data'First)) else 0);
      end loop;
   end Read;
   procedure Program (Addr : Unsigned_32; Data : Bytes.Byte_Array; OK : out Boolean) is
      N : Natural;
   begin
      Begin_Call (Addr, Data'Length, OK);
      --  Failure can occur after programming a prefix; no atomicity claim.
      N := (if OK then Data'Length else Data'Length / 2);
      for J in 0 .. N - 1 loop
         M.Storage (Natural (Addr) + J) :=
           M.Storage (Natural (Addr) + J) and Data (Data'First + J);
      end loop;
   end Program;
   procedure Erase (Addr : Unsigned_32; OK : out Boolean) is
   begin
      Begin_Call (Addr, Sector_Size, OK);
      if OK then
         M.Storage (Natural (Addr) .. Natural (Addr) + Sector_Size - 1) := (others => 255);
      end if;
   end Erase;
   function Rom_Chip_Size return Unsigned_32 is (Limit);
end Flash_IO;
