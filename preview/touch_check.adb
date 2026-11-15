with Ada.Text_IO; use Ada.Text_IO;
with Bytes;
with Touch_Model;
with X4_Touch;

procedure Touch_Check is
   package M renames Touch_Model;
   use type Bytes.Byte;
   X, Y : Natural;
   Contact, Home, Present : Boolean;

   procedure Poll (Status : Bytes.Byte; Expect_Contact, Expect_Home : Boolean;
                   Expect_X : Natural := 0; Expect_Y : Natural := 0) is
      Before_Acks : constant Natural := M.Acks;
      Before_Points : constant Natural := M.Points;
   begin
      M.Status := Status;
      X4_Touch.Read_Contact (X, Y, Contact, Home);
      pragma Assert (Contact = Expect_Contact and then Home = Expect_Home);
      pragma Assert (X = Expect_X and then Y = Expect_Y);
      pragma Assert (not M.Active and then M.Ends = M.Reports);
      pragma Assert (M.Acks = Before_Acks +
        (if M.Status_OK and then (Status and 16#80#) /= 0 then 1 else 0));
      pragma Assert (M.Points = Before_Points +
        (if M.Status_OK and then (Status and 16#80#) /= 0
          and then (Status and 16#10#) = 0 and then (Status and 15) > 0 then 1 else 0));
   end Poll;
begin
   --  All four probe outcomes, plus an absent controller.
   for At_Probe in 0 .. 4 loop
      M.Reset;
      M.Probe_Succeeds := At_Probe;
      X4_Touch.Initialize (Present);
      pragma Assert (Present = (At_Probe > 0));
      pragma Assert (M.Probes = (if At_Probe = 0 then 4 else At_Probe));
      pragma Assert (M.Resets = (if At_Probe in 1 .. 2 then 1 else 2));
      pragma Assert (M.Int_High = (At_Probe not in 1 .. 2));
      pragma Assert (M.Last_Address =
        (if At_Probe = 0 then 0 elsif At_Probe mod 2 = 1 then 16#5D# else 16#14#));
      if not Present then
         X4_Touch.Read_Contact (X, Y, Contact, Home);
         pragma Assert (not Contact and not Home and M.Reports = 0);
      end if;
   end loop;

   --  Every status byte, from a reset edge state, with extreme coordinates.
   for S in Bytes.Byte loop
      M.Reset;
      M.Probe_Succeeds := 1;
      X4_Touch.Initialize (Present);
      M.Data := (others => 255);
      declare
         Fresh : constant Boolean := (S and 16#80#) /= 0;
         Key : constant Boolean := Fresh and then (S and 16#10#) /= 0;
         Point : constant Boolean := Fresh and not Key and (S and 15) > 0;
      begin
         Poll (S, Point, Key, (if Point then 479 else 0), (if Point then 799 else 0));
         Poll (S, False, False);
      end;
   end loop;

   M.Reset;
   X4_Touch.Initialize (Present);
   M.Data := (0 => 16#23#, 1 => 1, 2 => 16#34#, 3 => 2, others => 0);
   Poll (16#81#, True, False, 291, 564);
   Poll (16#81#, False, False); -- held
   Poll (0, False, False); -- stale release must not reset the edge
   M.Status_OK := False;
   Poll (16#80#, False, False); -- failed release must not reset it either
   M.Status_OK := True;
   Poll (16#81#, False, False);
   Poll (16#90#, False, True); -- Home suppresses the held contact
   Poll (16#90#, False, False);
   Poll (16#81#, False, False); -- Home does not invent a touch release
   Poll (16#80#, False, False); -- authoritative release
   M.Point_OK := False;
   Poll (16#81#, False, False);
   M.Point_OK := True;
   Poll (16#81#, True, False, 291, 564); -- retry can deliver the edge
   Poll (16#80#, False, False);
   M.Data := (others => 0);
   Poll (16#81#, True, False, 0, 0);
   Put_Line ("touch: probe fallbacks, all status bytes, bounds, holds and failures passed");
end Touch_Check;
