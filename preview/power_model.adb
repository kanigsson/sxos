package body Power_Model is
   procedure Reset is
   begin
      Marks := (others => 0);
      Now := 0;
      Wake := Power_On;
      Default_Down := False;
      Script := (others => False);
      Script_Length := 0;
      Reads := 0;
      Released := 0;
      Held := 0;
      Prepared := 0;
      Slept := 0;
   end Reset;
end Power_Model;
