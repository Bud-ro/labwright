with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Text_Work;  use Lw.Text_Work;

package Lw.Texts with
  Pure,
  Always_Terminates
is

   function Found_Bound (Records : Record_Array) return Length;

   type Text_Counts is record
      Texts  : Length;
      Labels : Length;
      Runs   : Length;
   end record;

   procedure Compute
     (Sections    : Section_Array;
      Heaps       : Heap_Array;
      Records     : Record_Array;
      Pool        : Byte_Array;
      Objects     : Object_Row_Array;
      Font_Tables : Font_Table_Row_Array;
      Fonts       : Font_Row_Array;
      Work        : out Text_Work_Array;
      Found       : in out Found_Array;
      Key         : in out U64_Array;
      Order       : in out U32_Array;
      Runs        : in out Run_Array;
      Scopes      : in out Text_Scope_Array;
      Texts_Out   : in out Object_Text_Row_Array;
      Labels_Out  : in out Label_Row_Array;
      Runs_Out    : in out Text_Run_Row_Array;
      Counts      : out Text_Counts;
      Ok          : out Boolean)
   with
     Pre  => Heaps'First = 0 and then Records'First = 0 and then Pool'First = 0 and then Key'First = 0
       and then Order'First = 0 and then Objects'First = 0 and then Work'First = 0 and then Found'First = 0
       and then Runs'First = 0
       and then Scopes'First = 0 and then Texts_Out'First = 0 and then Labels_Out'First = 0
       and then Runs_Out'First = 0 and then Font_Tables'First = 0 and then Fonts'First = 0
       and then Work'Length = Objects'Length and then Labels_Out'Length = Objects'Length
       and then Texts_Out'Length = Found'Length and then Key'Length = Found'Length
       and then Order'Length = Found'Length and then Runs_Out'Length = Runs'Length,
     Post => Counts.Texts <= Texts_Out'Length and then Counts.Labels <= Labels_Out'Length
       and then Counts.Runs <= Runs_Out'Length;

end Lw.Texts;
