with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Draw_Hidden; use Lw.Draw_Hidden;

package Lw.Place_Heap with
  Pure,
  Always_Terminates
is

   type Heap_Item is record
      Box      : Rect;
      Object   : U32;
      Range_Of : U32;
   end record with
     Convention => C;

   type Heap_Item_Array is array (Index range <>) of Heap_Item;

   type List_Kind is (Cover, Icons, Furniture, Shells);

   type Segment is record
      First : Length;
      Stop  : Length;
   end record;

   type Segments is array (List_Kind) of Segment;

   type Counts is array (List_Kind) of Length;

   function Icon_Key_Known (Objects : Object_Row_Array; Facts : Facts_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R) and then Facts'First = 0 and then Facts'Length = Objects'Length;

   procedure Build_Lists
     (Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Drawn     : Flag_Array;
      Cover_L   : in out Heap_Item_Array;
      Icon_L    : in out Heap_Item_Array;
      Furn_L    : in out Heap_Item_Array;
      Shell_L   : in out Heap_Item_Array;
      N         : out Counts)
   with
     Pre  => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length and then Drawn'First = 0
       and then Drawn'Length = Objects'Length and then Cover_L'First = 0 and then Cover_L'Length = Objects'Length
       and then Icon_L'First = 0 and then Icon_L'Length = Objects'Length and then Furn_L'First = 0
       and then Furn_L'Length = Objects'Length and then Shell_L'First = 0 and then Shell_L'Length = Objects'Length,
     Post => N (Cover) <= Objects'Length and then N (Icons) <= Objects'Length and then N (Furniture) <= Objects'Length
       and then N (Shells) <= Objects'Length;

   procedure Advance (L : Heap_Item_Array; Count : Length; Range_Of : U32; S : out Segment) with
     Pre  => L'First = 0 and then Count <= L'Length,
     Post => S.Stop <= Count and then S.First <= S.Stop;

   function Is_Icon (Icon_L : Heap_Item_Array; S : Segment; R : Maybe_Rect) return Boolean with
     Pre => Icon_L'First = 0 and then S.Stop <= Icon_L'Length;

   function Is_Wrap (Objects : Object_Row_Array; Shell : Big; W : Big) return Boolean with
     Pre => Has_Row (Objects, Shell) and then Has_Row (Objects, W);

end Lw.Place_Heap;
