with Touch_Model;

package body Touch_IO with SPARK_Mode => Off is
   package M renames Touch_Model;
   function Selected return Boolean is (M.Active);
   procedure Configure is
   begin
      null;
   end Configure;
   procedure Reset (Int_Level : Boolean) is
   begin
      M.Resets := M.Resets + 1;
      M.Int_High := Int_Level;
   end Reset;
   procedure Probe (Addr : Address; OK : out Boolean) is
   begin
      M.Probes := M.Probes + 1;
      M.Last_Address := Addr;
      OK := M.Probes = M.Probe_Succeeds;
   end Probe;
   procedure Log_Found (Addr : Bytes.Byte) is
   begin
      M.Last_Address := Addr;
   end Log_Found;
   procedure Begin_Report is
   begin
      M.Reports := M.Reports + 1;
      M.Active := True;
   end Begin_Report;
   procedure End_Report is
   begin
      M.Ends := M.Ends + 1;
      M.Active := False;
   end End_Report;
   procedure Read_Status (Addr : Address; Value : out Bytes.Byte; OK : out Boolean) is
   begin
      M.Last_Address := Addr;
      Value := M.Status;
      OK := M.Status_OK;
   end Read_Status;
   procedure Read_Point (Addr : Address; Value : out Point_Bytes; OK : out Boolean) is
   begin
      M.Points := M.Points + 1;
      M.Last_Address := Addr;
      Value := M.Data;
      OK := M.Point_OK;
   end Read_Point;
   procedure Acknowledge (Addr : Address) is
   begin
      M.Last_Address := Addr;
      M.Acks := M.Acks + 1;
   end Acknowledge;
end Touch_IO;
