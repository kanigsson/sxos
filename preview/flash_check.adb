with Ada.Text_IO; use Ada.Text_IO;
with Bytes;
with Flash_Model;
with Int_Flash;
with Interfaces; use Interfaces;

procedure Flash_Check is
   package M renames Flash_Model;
   use type Bytes.Byte_Array;
   use type Bytes.Byte;
   type Sizes is array (Positive range <>) of Natural;
   OK : Boolean;
   Base : constant Unsigned_32 := Int_Flash.App_End;
   Data : Bytes.Byte_Array (7 .. 7 + 2052 - 1);
   Got : Bytes.Byte_Array (Data'Range);

   procedure Round_Trip (Len : Natural) is
      Input : Bytes.Byte_Array (3 .. 3 + Len - 1);
      Output : Bytes.Byte_Array (Input'Range);
   begin
      M.Reset;
      for I in Input'Range loop
         Input (I) := Bytes.Byte ((I - Input'First) mod 251);
      end loop;
      Int_Flash.Program (Base, Input, OK);
      pragma Assert (OK and then M.Calls = (Len + 1023) / 1024);
      M.Calls := 0;
      Int_Flash.Read (Base, Output, OK);
      pragma Assert (OK and then Input = Output and then M.Calls = (Len + 1023) / 1024);
      if Len > 0 then
         pragma Assert (M.Last_Length = (if Len mod 1024 = 0 then 1024 else Len mod 1024));
         pragma Assert (M.Last_Address = Base + Unsigned_32 (((Len - 1) / 1024) * 1024));
      end if;
   end Round_Trip;

   procedure Reject (Addr : Unsigned_32; Len : Natural) is
      Buf : Bytes.Byte_Array (0 .. Len - 1) := (others => 77);
   begin
      M.Calls := 0;
      Int_Flash.Program (Addr, Buf, OK);
      pragma Assert (not OK and then M.Calls = 0);
      Int_Flash.Read (Addr, Buf, OK);
      pragma Assert (not OK and then M.Calls = 0);
      pragma Assert (for all B of Buf => B = 0);
   end Reject;
begin
   for N of Sizes'(0, 4, 1020, 1024, 1028, 2048, 2052, 4096) loop
      Round_Trip (N);
   end loop;
   Reject (Base - 4, 4);
   Reject (Base + 1, 4);
   Reject (Base, 1);
   Reject (Base, 1025);
   Reject (Int_Flash.Limit, 4);
   Reject (Int_Flash.Limit + 4, 4);
   Reject (Unsigned_32'Last - 3, 4);
   Reject (Int_Flash.Limit - 4, 8);

   --  High-index slices must not overflow in the caller or the transport.
   declare
      High : Bytes.Byte_Array (Natural'Last - 3 .. Natural'Last) := (others => 42);
   begin
      M.Reset;
      Int_Flash.Program (Int_Flash.Limit - 4, High, OK);
      pragma Assert (OK);
      High := (others => 0);
      Int_Flash.Read (Int_Flash.Limit - 4, High, OK);
      pragma Assert (OK and then (for all B of High => B = 42));
   end;

   for I in Data'Range loop
      Data (I) := Bytes.Byte ((I - Data'First) mod 251);
   end loop;
   for Cut in 1 .. 3 loop
      M.Reset;
      M.Fail_At := Cut;
      Int_Flash.Program (Base, Data, OK);
      pragma Assert (not OK and then M.Calls = Cut);
      declare
         Written : constant Natural := (Cut - 1) * 1024 + (if Cut < 3 then 512 else 2);
      begin
         for J in 0 .. Data'Length - 1 loop
            pragma Assert (M.Storage (Natural (Base) + J) =
              (if J < Written then Data (Data'First + J) else 255));
         end loop;
      end;
      M.Reset;
      Int_Flash.Program (Base, Data, OK);
      pragma Assert (OK);
      M.Calls := 0;
      M.Fail_At := Cut;
      Got := (others => 77);
      Int_Flash.Read (Base, Got, OK);
      pragma Assert (not OK and then M.Calls = Cut);
      for J in 0 .. Data'Length - 1 loop
         pragma Assert (Got (Got'First + J) =
           (if J < (Cut - 1) * 1024 then Data (Data'First + J) else 0));
      end loop;
   end loop;

   M.Reset;
   M.Storage (Natural (Base) .. Natural (Base) + Int_Flash.Sector_Size) := (others => 0);
   Int_Flash.Erase (Base + 4, OK);
   pragma Assert (not OK and then M.Calls = 0);
   Int_Flash.Erase (Int_Flash.Limit, OK);
   pragma Assert (not OK and then M.Calls = 0);
   Int_Flash.Erase (Base, OK);
   pragma Assert (OK and then M.Calls = 1);
   pragma Assert (for all I in Natural (Base) .. Natural (Base) + Int_Flash.Sector_Size - 1 =>
                    M.Storage (I) = 255);
   pragma Assert (M.Storage (Natural (Base) + Int_Flash.Sector_Size) = 0);
   pragma Assert (Int_Flash.Rom_Chip_Size = Int_Flash.Limit);
   Put_Line ("flash: range/alignment, chunk boundaries, high indices and partial failures passed");
end Flash_Check;
