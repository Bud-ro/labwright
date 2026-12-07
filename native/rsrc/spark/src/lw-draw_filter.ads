with Lw.Table_Rows;   use Lw.Table_Rows;
with Lw.Graph_Query;  use Lw.Graph_Query;
with Lw.Draw_Hidden;  use Lw.Draw_Hidden;

package Lw.Draw_Filter with
  Pure,
  Always_Terminates
is

   Max_Extent : constant := 8000;

   function Is_Text_Label_Class (Class : U16) return Boolean;

   function Is_Control_Terminal (Class : U16) return Boolean;

   function Under_Constant (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R);

   function Drawable (Objects : Object_Row_Array; Hidden : Flag_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R) and then Hidden'First = 0 and then Hidden'Length = Objects'Length;

end Lw.Draw_Filter;
