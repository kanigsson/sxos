with Interfaces; use Interfaces;
with Power_IO;

package body Power with SPARK_Mode => On, Refined_State => (Boot_State => Show_Splash) is
   Show_Splash : Boolean := False;
   function Turning_On return Boolean is (Show_Splash);
   Resume_Mark : constant Unsigned_32 := 16#5245_534D#;
   Off_Mark : constant Unsigned_32 := 16#4F46_4621#;

   procedure Deep_Sleep with No_Return, Always_Terminates => False;

   function Button_Down return Boolean is
      Down : Boolean;
   begin
      Down := Power_IO.Button_Down;
      return Down;
   end Button_Down;

   function Held_From (Start : Unsigned_64) return Boolean
     with Side_Effects, Always_Terminates => False
   is
      Up : Natural range 0 .. 3 := 0;
      Now : Unsigned_64;
      Down : Boolean;
   begin
      loop
         pragma Loop_Invariant (Up < 3);
         Now := Power_IO.Milliseconds;
         if Now - Start >= Unsigned_64 (Power_On_Hold * 1000.0) then
            return True;
         end if;
         Down := Button_Down;
         Up := (if Down then 0 else Up + 1);
         if Up = 3 then
            return False;
         end if;
         Power_IO.Pause (10);
      end loop;
   end Held_From;

   procedure Initialize is
      Start : Unsigned_64;
      From_Sleep, Cold_Boot, Was_Off, Held : Boolean;
      Mark : Unsigned_32;
   begin
      Start := Power_IO.Milliseconds;
      Power_IO.Configure (From_Sleep, Cold_Boot);
      Mark := Power_IO.Read_Mark (Power_IO.Off);
      Was_Off := From_Sleep and then Mark = Off_Mark;
      Show_Splash := Cold_Boot or else Was_Off;
      if Was_Off then
         Held := Held_From (Start);
         if not Held then
            Deep_Sleep;
         end if;
         Power_IO.Write_Mark (Power_IO.Off, 0);
      end if;
      Power_IO.Release_Pads;
      Power_IO.Log_Boot (Was_Off);
   end Initialize;

   function Resume_Safe return Boolean is
      Mark : Unsigned_32;
   begin
      Mark := Power_IO.Read_Mark (Power_IO.Resume);
      return Mark /= Resume_Mark;
   end Resume_Safe;

   procedure Begin_Resume is
   begin
      Power_IO.Write_Mark (Power_IO.Resume, Resume_Mark);
   end Begin_Resume;

   procedure End_Resume is
   begin
      Power_IO.Write_Mark (Power_IO.Resume, 0);
   end End_Resume;

   procedure Sleep (Off : Boolean := False) is
   begin
      Power_IO.Write_Mark (Power_IO.Off, (if Off then Off_Mark else 0));
      Power_IO.Hold_Pads;
      Power_IO.Log_Sleep (Off);
      Deep_Sleep;
   end Sleep;

   procedure Deep_Sleep is
      Released : Natural range 0 .. 5 := 0;
      Down : Boolean;
   begin
      while Released < 5 loop
         Power_IO.Pause (20);
         Down := Button_Down;
         Released := (if Down then 0 else Released + 1);
      end loop;
      Power_IO.Prepare_Sleep;
      Power_IO.Pause (20);
      Power_IO.Enter_Sleep;
   end Deep_Sleep;
end Power;
