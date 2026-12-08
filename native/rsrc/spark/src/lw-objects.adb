with Lw.Derived_Tags;
with Lw.Heap_Ids;       use Lw.Heap_Ids;
with Lw.Object_Walk;    use Lw.Object_Walk;
with Lw.Object_Places;  use Lw.Object_Places;
with Lw.Object_Roles;   use Lw.Object_Roles;
with Lw.Object_Types;   use Lw.Object_Types;
with Lw.Oid_Index;

package body Lw.Objects is

   function Heap_Tag (K : Heap_Kind) return U32 is
     (if K = Diagram then Lw.Derived_Tags.Bdhb else Lw.Derived_Tags.Fphb);

   procedure Finish (O : in out Object_Row; W : Work_Row) is
   begin
      if W.Label = Caption then
         O.Label := W.Text;
      end if;
      O.Flags := (if W.Flags.Known then W.Flags.Value else 0);
      O.Short_Text := W.Short_Text;
      if W.Bounded then
         O.Has_Bounds := 1;
         O.Left := Signed (W.Placed (Left));
         O.Top := Signed (W.Placed (Top));
         O.Right := Signed (W.Placed (Right));
         O.Bottom := Signed (W.Placed (Bottom));
      end if;
      O.Background := W.Shade (Background);
      O.Foreground := W.Shade (Foreground);
      O.Content := W.Shade (Content);
      O.Chrome := W.Shade (Chrome_Color);
   end Finish;

   procedure Walk_Kind
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Pool     : Byte_Array;
      Classes  : Class_Row_Array;
      Objects  : in out Object_Row_Array;
      Work     : in out Work_Array;
      Refs     : in out Reference_Row_Array;
      Scopes   : in out Scope_Array;
      S        : in out Walk_State)
   with
     Pre  => Heaps'First = 0 and then Records'First = 0 and then Pool'First = 0 and then Classes'First = 0
       and then Fits (S, Objects, Work, Refs, Scopes),
     Post => Fits (S, Objects, Work, Refs, Scopes) and then S.Objects >= S.Objects'Old
   is
      First : Big;
   begin
      for Sec of Sections loop
         pragma Loop_Invariant (Fits (S, Objects, Work, Refs, Scopes) and then S.Objects >= S.Objects'Loop_Entry);
         if Sec.Tag = Heap_Tag (S.Kind) and then Sec.Body_Table = Code (T_Heap) and then Big (Sec.Head) < Heaps'Length
         then
            First := S.Objects;
            Walk_Heap (Records, Pool, Heaps (Big (Sec.Head)).Records_First, Heaps (Big (Sec.Head)).Records_Count,
                       Objects, Work, Refs, Scopes, S);
            Correct (Objects, Work, First, S.Objects, S.Kind);
            Assign_Roles (Objects, Work, Classes, First, S.Objects, S.Kind);
         end if;
      end loop;
   end Walk_Kind;

   procedure Compute
     (Sections     : Section_Array;
      Heaps        : Heap_Array;
      Records      : Record_Array;
      Pool         : Byte_Array;
      Words        : Word_Array;
      Types        : Type_Array;
      Pools        : Pool_Array;
      Heap_Types   : Heap_Types_Array;
      Classes      : Class_Row_Array;
      Objects      : in out Object_Row_Array;
      Work         : in out Work_Array;
      Refs         : in out Reference_Row_Array;
      Scopes       : in out Scope_Array;
      Key          : in out U64_Array;
      Order        : in out U32_Array;
      Object_Count : out Big;
      Ref_Count    : out Big;
      Ok           : out Boolean)
   is
      S            : Walk_State := (Objects => 0, Refs => 0, Depth => 0, Kind => Diagram, Runs => Idle, Failed => False);
      Diagram_Stop : Big;
      J            : Join;
   begin
      Walk_Kind (Sections, Heaps, Records, Pool, Classes, Objects, Work, Refs, Scopes, S);
      Diagram_Stop := S.Objects;
      S.Kind := Panel;
      Walk_Kind (Sections, Heaps, Records, Pool, Classes, Objects, Work, Refs, Scopes, S);
      Object_Count := S.Objects;
      Ref_Count := S.Refs;
      Ok := not S.Failed;
      for R in 0 .. Object_Count - 1 loop
         Finish (Objects (R), Work (R));
      end loop;
      Bubble_Labels (Objects, Work, Pool, 0, Diagram_Stop);
      Bubble_Labels (Objects, Work, Pool, Diagram_Stop, Object_Count);
      Lw.Oid_Index.Build (Objects, Object_Count, Key, Order);
      J := Type_Join (Sections, Pools, Heap_Types);
      Set_Types (Objects, Work, Object_Count, J, Words, Types);
      if J.Resolvable then
         Follow_Dco (Objects, Work, Diagram_Stop, Key, Order, Object_Count);
      end if;
      Produced (Objects, Work, Object_Count);
      Lw.Object_Types.Targets (Refs, Ref_Count, Key, Order, Object_Count);
   end Compute;

end Lw.Objects;
