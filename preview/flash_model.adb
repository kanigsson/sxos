package body Flash_Model is
   procedure Reset is
   begin
      Storage := (others => 255);
      Calls := 0;
      Fail_At := Natural'Last;
      Last_Address := 0;
      Last_Length := 0;
   end Reset;
end Flash_Model;
