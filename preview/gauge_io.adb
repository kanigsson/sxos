with Gauge_Model;

package body Gauge_IO with SPARK_Mode => Off is
   package M renames Gauge_Model;
   procedure Configure is
   begin
      null;
   end Configure;
   procedure Charging (Value : out Boolean) is
   begin
      Value := M.Charge;
   end Charging;
   procedure Read_Reg (Reg : Bytes.Byte; Value : out Bytes.Byte; OK : out Boolean) is
   begin
      M.Reads := M.Reads + 1;
      OK := M.Reads /= M.Fail_Read;
      Value := (if OK then M.Registers (Natural (Reg)) else 0);
   end Read_Reg;
   procedure Write_Reg (Reg, Value : Bytes.Byte; OK : out Boolean) is
   begin
      M.Writes := M.Writes + 1;
      OK := M.Writes /= M.Fail_Write;
      if OK then
         M.Registers (Natural (Reg)) := Value;
      end if;
   end Write_Reg;
   procedure Pause (Ms : Positive) is
   begin
      M.Pauses := M.Pauses + Ms;
   end Pause;
   procedure Log_Upload is
   begin
      M.Uploads := M.Uploads + 1;
   end Log_Upload;
   procedure Log_Ready (Ready : Boolean) is
   begin
      M.Reported_Ready := Ready;
   end Log_Ready;
end Gauge_IO;
