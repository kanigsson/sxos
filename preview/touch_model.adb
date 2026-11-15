package body Touch_Model is
   procedure Reset is
   begin
      Active := False;
      Probes := 0;
      Resets := 0;
      Reports := 0;
      Points := 0;
      Acks := 0;
      Ends := 0;
      Int_High := False;
      Last_Address := 0;
      Status := 0;
      Status_OK := True;
      Point_OK := True;
      Data := (others => 0);
   end Reset;
end Touch_Model;
