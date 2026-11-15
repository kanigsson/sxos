with Ada.Text_IO; use Ada.Text_IO;
with Interfaces; use Interfaces;
with Power;
with Power_IO;
with Power_Model;

procedure Power_Check is
   package M renames Power_Model;
   Off_Mark : constant Unsigned_32 := 16#4F46_4621#;
   Safe : Boolean;

   procedure Start_Off is
   begin
      M.Reset;
      M.Wake := M.Button_Wake;
      M.Marks (Power_IO.Off) := Off_Mark;
   end Start_Off;

   procedure Expect_Sleep (Off : Boolean) is
   begin
      begin
         Power.Sleep (Off);
      exception
         when M.Slept_Event => null;
      end;
      pragma Assert (M.Slept = 1 and then M.Prepared = 1 and then M.Held = 1);
      pragma Assert (M.Marks (Power_IO.Off) = (if Off then Off_Mark else 0));
      pragma Assert (M.Released = 0);
   end Expect_Sleep;
begin
   M.Reset;
   --  Random RTC contents are not interpreted as an off request on power-on.
   M.Marks (Power_IO.Off) := Off_Mark;
   Power.Initialize;
   pragma Assert (M.Released = 1 and then M.Reads = 0 and then M.Slept = 0);
   pragma Assert (Power.Turning_On);
   Safe := Power.Resume_Safe;
   pragma Assert (Safe);
   Power.Begin_Resume;
   Safe := Power.Resume_Safe;
   pragma Assert (not Safe);
   Power.End_Resume;
   Safe := Power.Resume_Safe;
   pragma Assert (Safe);

   for Wake in M.Button_Wake .. M.Other_Reset loop
      M.Reset;
      M.Wake := Wake;
      Power.Initialize;
      pragma Assert (not Power.Turning_On);
   end loop;

   Start_Off;
   M.Default_Down := True;
   Power.Initialize;
   pragma Assert (Power.Turning_On);
   pragma Assert (M.Now = 1000 and then M.Reads = 100 and then M.Released = 1);
   pragma Assert (M.Marks (Power_IO.Off) = 0 and then M.Slept = 0);

   --  Two released samples are a bounce; three cause immediate resleep.
   Start_Off;
   M.Script_Length := 3;
   M.Script (1 .. 3) := (False, False, True);
   M.Default_Down := True;
   Power.Initialize;
   pragma Assert (M.Now = 1000 and then M.Released = 1 and then M.Slept = 0);
   Start_Off;
   begin
      Power.Initialize;
   exception
      when M.Slept_Event => null;
   end;
   pragma Assert (M.Now = 140 and then M.Slept = 1 and then M.Released = 0);
   pragma Assert (M.Marks (Power_IO.Off) = Off_Mark);

   --  Elapsed-time subtraction remains valid across the unsigned tick wrap.
   Start_Off;
   M.Now := Unsigned_64'Last - 500;
   M.Default_Down := True;
   Power.Initialize;
   pragma Assert (M.Now = 499 and then M.Released = 1 and then M.Slept = 0);

   M.Reset;
   Expect_Sleep (False);
   pragma Assert (M.Now = 120 and then M.Reads = 5);
   M.Reset;
   M.Script_Length := 5;
   M.Script (1 .. 5) := (False, False, False, False, True);
   Expect_Sleep (True);
   pragma Assert (M.Now = 220 and then M.Reads = 10);
   Put_Line ("power: resume markers, wake hold, bounce rejection, release wait and tick wrap passed");
end Power_Check;
