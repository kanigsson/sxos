with Bytes;
with Touch_IO;

--  Test controls and bus trace for the native GT911 transport.
package Touch_Model is
   Active : Boolean := False;
   Probe_Succeeds : Natural range 0 .. 4 := 1; --  0: absent
   Probes, Resets, Reports, Points, Acks, Ends : Natural := 0;
   Int_High : Boolean := False;
   Last_Address : Bytes.Byte := 0;
   Status : Bytes.Byte := 0;
   Status_OK, Point_OK : Boolean := True;
   Data : Touch_IO.Point_Bytes := (others => 0);
   procedure Reset;
end Touch_Model;
