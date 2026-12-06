with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Summaries with
  Pure,
  Always_Terminates
is

   type Link_List_Row_Array is array (Index range <>) of Link_List_Row;

   type Sources is record
      Base          : Length;
      Library_Count : Length;
   end record;

   function Library_Bound (Sections : Section_Table; Blocks : Text_Block_Row_Array) return Length;

   procedure Build
     (Sections    : Section_Table;
      Heaps       : Heap_Table;
      Records     : Record_Table;
      Pool        : Bytes;
      Texts       : Text_Table;
      Types       : Type_Table;
      Versions    : Version_Row_Array;
      Font_Tables : Font_Table_Row_Array;
      Fonts       : Font_Row_Array;
      Blocks      : Text_Block_Row_Array;
      Link_Lists  : Link_List_Row_Array;
      Objects     : Object_Row_Array;
      Base        : Length;
      Summary     : out Summary_Row;
      Libraries   : in out Text_Array;
      Made        : out Length)
   with
     Pre  => Pool'First = 0 and then Objects'First = 0 and then Base <= U32_Last,
     Post => Made <= Libraries'Length;

end Lw.Summaries;
