with Lw.Rows;        use Lw.Rows;
with Lw.Heap_Ids;    use Lw.Heap_Ids;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Text_Work;   use Lw.Text_Work;

package Lw.Text_Walk with
  Pure,
  Always_Terminates
is

   type Run_Capture is record
      Active   : Boolean;
      Owner    : U32;
      Depth    : Length;
      Run_Open : Boolean;
      First    : Length;
      Start    : U32;
      Font     : U32;
   end record;

   Idle : constant Run_Capture :=
     (Active => False, Owner => None, Depth => 0, Run_Open => False, First => 0, Start => 0, Font => 0);

   type Text_State is record
      Objects  : Length;
      Found    : Length;
      Runs     : Length;
      Depth    : Length;
      Kind     : Heap_Kind;
      Selector : U32;
      Cap      : Run_Capture;
      Failed   : Boolean;
   end record;

   function Fits
     (S      : Text_State;
      Objects : Object_Row_Array;
      Work   : Text_Work_Array;
      Found  : Found_Array;
      Runs   : Run_Array;
      Scopes : Text_Scope_Array) return Boolean
   is (Objects'First = 0 and then Work'First = 0 and then Found'First = 0 and then Runs'First = 0
       and then Scopes'First = 0 and then Work'Length = Objects'Length and then S.Objects <= Objects'Length
       and then S.Found <= Found'Length and then S.Runs <= Runs'Length and then S.Depth <= Scopes'Length
       and then S.Cap.First <= S.Runs);

   procedure Walk_Heap
     (Records : Record_Array;
      Pool    : Byte_Array;
      First   : U32;
      Count   : U32;
      Objects : Object_Row_Array;
      Work    : in out Text_Work_Array;
      Found   : in out Found_Array;
      Runs    : in out Run_Array;
      Scopes  : in out Text_Scope_Array;
      S       : in out Text_State)
   with
     Pre  => Records'First = 0 and then Fits (S, Objects, Work, Found, Runs, Scopes) and then Pool'First = 0,
     Post => Fits (S, Objects, Work, Found, Runs, Scopes);

end Lw.Text_Walk;
