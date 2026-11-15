with Card_Reader;
pragma Elaborate_All (Card_Reader);
with Display_IO;
with Touch_IO;
pragma Elaborate_All (Touch_IO);

--  Device application, callable one poll at a time by native tests.

package Application
  with
    SPARK_Mode        => On,
    Abstract_State    => State,
    Initial_Condition => Consistent and then not Ready
is
   type Mode is (Library, Reading, Menu, Contents, Settings);
   function Consistent return Boolean
   with Ghost;
   function Ready return Boolean;
   procedure Initialize (Success : out Boolean)
   with
     Pre               =>
       Consistent and then not Ready and then not Display_IO.Selected,
     Post              => Consistent and then Ready = Success,
     Always_Terminates => False;
   procedure Poll
   with
     Pre               => Consistent and then Ready,
     Post              => Consistent and then Ready,
     Always_Terminates => False;
   function Current_Mode return Mode;
   function Selected_Book return Natural;
   function Book_Count return Natural
   with Pre => Consistent;
end Application;
