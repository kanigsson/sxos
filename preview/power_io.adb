with Power_Model;
package body Power_IO with SPARK_Mode => Off is
   package M renames Power_Model;
   use type M.Wake_Cause;
   function Milliseconds return Unsigned_64 is
   begin
      return M.Now;
   end Milliseconds;
   procedure Pause (Ms : Positive) is
   begin
      M.Now := M.Now + Unsigned_64 (Ms);
   end Pause;
   procedure Configure (From_Deep_Sleep, Cold_Boot : out Boolean) is
   begin
      Cold_Boot := M.Wake = M.Power_On;
      From_Deep_Sleep := M.Wake = M.Button_Wake;
   end Configure;
   function Button_Down return Boolean is
   begin
      M.Reads := M.Reads + 1;
      return (if M.Reads <= M.Script_Length then M.Script (M.Reads) else M.Default_Down);
   end Button_Down;
   function Read_Mark (Kind : Mark_Kind) return Unsigned_32 is
   begin
      return M.Marks (Kind);
   end Read_Mark;
   procedure Write_Mark (Kind : Mark_Kind; Value : Unsigned_32) is
   begin
      M.Marks (Kind) := Value;
   end Write_Mark;
   procedure Release_Pads is
   begin
      M.Released := M.Released + 1;
   end Release_Pads;
   procedure Hold_Pads is
   begin
      M.Held := M.Held + 1;
   end Hold_Pads;
   procedure Prepare_Sleep is
   begin
      M.Prepared := M.Prepared + 1;
   end Prepare_Sleep;
   procedure Enter_Sleep is
   begin
      M.Slept := M.Slept + 1;
      raise M.Slept_Event;
   end Enter_Sleep;
   procedure Log_Boot (Was_Off : Boolean) is
   begin
      null;
   end Log_Boot;
   procedure Log_Sleep (Off : Boolean) is
   begin
      null;
   end Log_Sleep;
end Power_IO;
