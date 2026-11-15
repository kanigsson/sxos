package body Gauge_Model is
   procedure Reset is
   begin
      Registers := (others => 0);
      Registers (0) := 16#0D#;
      Registers (4) := 57;
      Reads := 0;
      Writes := 0;
      Pauses := 0;
      Uploads := 0;
      Fail_Read := Natural'Last;
      Fail_Write := Natural'Last;
      Charge := False;
      Reported_Ready := False;
   end Reset;
end Gauge_Model;
