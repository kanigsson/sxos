with Display_Model;

package body Display_IO with SPARK_Mode => Off is
   Active : Boolean := False;
   Ready : Boolean := False;
   function Initialized return Boolean is (Ready);
   function Selected return Boolean is (Active);
   procedure Initialize (Variant : out Byte) is
   begin
      Variant := Display_Model.Variant;
      Ready := True;
   end Initialize;
   procedure Begin_Data is
   begin
      Active := True;
      Display_Model.Select_Data;
   end Begin_Data;
   procedure End_Data is
   begin
      Active := False;
   end End_Data;
   procedure Send_Selected (Data : Mono_Frame.Byte_Array) is
   begin
      for B of Data loop
         Display_Model.Data (B);
      end loop;
   end Send_Selected;
   procedure Command (Code : Byte) is
   begin
      Display_Model.Command (Code);
   end Command;
   procedure Data_Byte (Value : Byte) is
   begin
      Display_Model.Data (Value);
   end Data_Byte;
   procedure Wait_Ready (Timeout_Ms : Positive := 10_000) is null;
   procedure Wait_UC_Idle (Timeout_Ms : Positive := 15_000) is null;
   procedure Wait_Refresh is null;
   procedure Reset_Panel (Low_Ms, High_Ms : Positive) is null;
   procedure Pause (Ms : Positive) is null;
   procedure Log (Message : String) is null;
   procedure Start_Timer is null;
   procedure Report_Time (Label : String) is null;
end Display_IO;
