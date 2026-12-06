with Lw.Rows;       use Lw.Rows;
with Lw.Heap_Ids;   use Lw.Heap_Ids;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Object_Work with
  Pure,
  Always_Terminates
is

   type Side is (Top, Left, Bottom, Right);

   subtype Short is Big range -2 ** 15 .. 2 ** 15 - 1;

   type Wrapped is array (Side) of U32;

   type Locals is array (Side) of Short;

   type Color is (Background, Foreground, Content, Chrome_Color);

   type Colors is array (Color) of U32;

   type Label_State is (No_Label, Caption, Short_Label);

   type Evidence is (Foreign, Path_Evidence, Items, Numeric_Evidence, Integer_Evidence);

   type Evidence_Set is array (Evidence) of Boolean;

   type Optional is record
      Known : Boolean;
      Value : U32;
   end record;

   type Work_Row is record
      Origin      : Wrapped;
      Placed      : Wrapped;
      Local       : Locals;
      Bounded     : Boolean;
      Holds       : Boolean;
      Type_Desc   : Optional;
      Dco         : Optional;
      Flags       : Optional;
      Primitive   : Optional;
      Label       : Label_State;
      Text        : Span;
      Shade       : Colors;
      Short_Text  : U32;
      Seen        : Evidence_Set;
      Pane_Of     : U32;
      Grouped     : Boolean;
   end record with
     Convention => C;

   function Blank_Work return Work_Row is
     ((Origin => [others => 0], Placed => [others => 0], Local => [others => 0], Bounded => False, Holds => False,
      Type_Desc => (False, 0), Dco => (False, 0), Flags => (False, 0), Primitive => (False, 0), Label => No_Label,
      Text => (0, 0), Shade => [others => None], Short_Text => 0, Seen => [others => False], Pane_Of => None,
      Grouped => False));

   type Work_Array is array (Index range <>) of Work_Row;

   type Scope_Row is record
      Stop   : U32;
      Object : U32;
      Owner  : U32;
      Closed : Boolean;
      Id     : U16;
   end record with
     Convention => C;

   type Scope_Array is array (Index range <>) of Scope_Row;

   function Wrap (V : Big) return U32 is (U32'Mod (V));

   function Signed (W : U32) return I32 is
     (if W < 2 ** 31 then I32 (W) else I32 (Big (W) - 2 ** 32));

   function Valid_Object (Objects : Object_Row_Array; Count : Big; R : U32) return Boolean is
     (R /= None and then Big (R) < Count and then Count <= Objects'Length and then Objects'First = 0);

   function Blank_Object return Object_Row is
     ((Oid => 0, Record_Of => 0, Parent => None, End_Of => 0, Class_Code => 0, Heap => 0, Role => 0, Flags => 0,
      Left => 0, Top => 0, Right => 0, Bottom => 0, Has_Bounds => 0, Depth => 0, Carries => 0, Carries_Basis => 0,
      Holds_Terminals => 0, Label => (0, 0), Short_Text => 0, Type_Of => None, Background => None,
      Foreground => None, Content => None, Chrome => None));

   type Carries_Basis is (Unknown_Basis, Type_Basis, Evidence_Basis, Catalogue_Basis);

   function Code (B : Carries_Basis) return U8 is (U8 (Carries_Basis'Pos (B)));

   function Kind_Of (O : Object_Row) return Heap_Kind is (if O.Heap = Code (Panel) then Panel else Diagram);

end Lw.Object_Work;
